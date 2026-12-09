;;; elfeed-summary-summarize.el --- Batch fetch & update summaries for Elfeed  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (elfeed "3.5"))
;; Keywords: news
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; This module provides batch operations for Elfeed entries, mainly
;; `elfeed-summary-fetch-batch-articles' which:
;;   1. Collects URLs from a list of entries.
;;   2. Calls an external Node.js script to fetch/analyse the content.
;;   3. Parses the returned JSON and saves summaries to each entry.
;;   4. Optionally indexes entries and refreshes the Elfeed UI.
;;
;; Additional helpers (tagging, zotra integration, JSON parsing) are
;; also defined here or declared with `declare-function' if placed
;; elsewhere.
;;
;;; Code:

(require 'elfeed-summary-utils)
(require 'json)

(declare-function elfeed-summary--zotra-integrate-entry "elfeed-summary-zotra" (entry))
(declare-function elfeed-summary-db-index-entry-async "elfeed-summary-operations" (entry))
(declare-function json-read-file "json" (file))

(defvar elfeed-summary-fetch-timeout)
(defvar elfeed-summary-node-fetch-script)
(defvar elfeed-summary--batch-process nil)
(defvar elfeed-summary--auto-timer nil)
(defcustom elfeed-summary-auto-summarize t
  "Whether to summarize high-score articles after an interactive feed update."
  :type 'boolean :group 'elfeed-summary)

(defun elfeed-summary-fetch-batch-articles (entries)
  "Fetch AI summaries for ENTRIES asynchronously.
In search mode, use marked entries, the region, or the entry at point.
In show mode, use the current entry.  A failed process leaves tags unchanged."
  (interactive
   (list (cond ((derived-mode-p 'elfeed-search-mode) (elfeed-search-selected))
               ((derived-mode-p 'elfeed-show-mode) (list (elfeed-summary--get-current-entry)))
               (t (user-error "Not in an Elfeed buffer")))))
  (when (and (processp elfeed-summary--batch-process)
             (process-live-p elfeed-summary--batch-process))
    (user-error "A summary batch is already running"))
  (unless (executable-find "node") (user-error "Node.js is not installed"))
  (unless (and (stringp elfeed-summary-node-fetch-script)
               (file-readable-p elfeed-summary-node-fetch-script))
    (user-error "Configure elfeed-summary-node-fetch-script first"))
  (setq entries (seq-filter (lambda (entry)
                              (let ((url (elfeed-entry-link entry)))
                                (and (stringp url) (not (string-blank-p url))
                                     (not (string-match-p "[\r\n]" url)))))
                            entries))
  (unless entries (user-error "No entries with valid URLs"))
  (let (input output proc timer log)
    (condition-case err
        (progn
          (setq input (make-temp-file "elfeed-urls-"))
          (setq output (make-temp-file "elfeed-results-"))
          ;; Populate the input BEFORE starting Node.
          (let ((coding-system-for-write 'utf-8-unix))
            (with-temp-file input
              (insert (mapconcat #'identity
                                 (delete-dups (mapcar #'elfeed-entry-link entries))
                                 "\n") "\n")))
          (setq log (generate-new-buffer " *elfeed-fetch-log*"))
          (setq proc
                (make-process
                 :name "elfeed-fetch-batch"
                 :buffer log
                 :command (list "node" (expand-file-name elfeed-summary-node-fetch-script)
                                input output)
                 :coding 'utf-8-unix :noquery t :connection-type 'pipe
                 :sentinel
                 (lambda (process _event)
                   (when (memq (process-status process) '(exit signal failed))
                     (unless (process-get process 'elfeed-summary-handled)
                       (process-put process 'elfeed-summary-handled t)
                       (when (timerp timer) (cancel-timer timer))
                       (unwind-protect
                           (condition-case failure
                               (if (and (eq (process-status process) 'exit)
                                        (zerop (process-exit-status process)))
                                   (elfeed-summary--consume-batch output entries)
                                 (message "Summary process failed (%s): %s"
                                          (process-exit-status process)
                                          (if (buffer-live-p (process-buffer process))
                                              (with-current-buffer (process-buffer process)
                                                (string-trim (buffer-string)))
                                            "No process log")))
                             (error (message "Update summary failed: %S" failure)))
                         (ignore-errors (delete-file input))
                         (ignore-errors (delete-file output))
                         (when (buffer-live-p (process-buffer process))
                           (kill-buffer (process-buffer process)))))))))
          (setq timer
                (run-at-time elfeed-summary-fetch-timeout nil
                             (lambda ()
                               (when (process-live-p proc)
                                 (message "Summary process timed out")
                                 (delete-process proc)))))
          (setq elfeed-summary--batch-process proc)
          (message "AI summarizing %d entries..." (length entries))
          proc)
      (error
       (when (and proc (process-live-p proc)) (delete-process proc))
       (when (timerp timer) (cancel-timer timer))
       (when input (ignore-errors (delete-file input)))
       (when output (ignore-errors (delete-file output)))
       (when (buffer-live-p log) (kill-buffer log))
       (signal (car err) (cdr err))))))

(defun elfeed-summary--consume-batch (file entries)
  "Read summary results from FILE and update ENTRIES."
  (let ((result (with-temp-buffer
                  (insert-file-contents file)
                  (elfeed-summary--parse-json-result
                   (json-parse-buffer :object-type 'hash-table :array-type 'array
                                      :null-object nil :false-object nil)))))
    (dolist (entry entries)
      (condition-case err
          (let ((summary (gethash (elfeed-entry-link entry) result)))
            (if (and (stringp summary) (not (string-blank-p summary)))
                (progn
                  (elfeed-summary--save-summary entry summary)
                  (when (fboundp 'elfeed-summary-db-index-entry-async)
                    (elfeed-summary-db-index-entry-async entry)))
              ;; Preserve existing summaries on a failed refresh.
              ;; Leave to-summarize so the request can be retried.
              (when (and (stringp summary)
                         (not (elfeed-meta entry :summary)))
                (elfeed-summary--elfeed-tag-1 entry 'NO-CONTEXT)
                (elfeed-summary--elfeed-untag-1 entry 'to-summarize)))
            (when (fboundp 'elfeed-summary--zotra-integrate-entry)
              (condition-case zot-err
                  (elfeed-summary--zotra-integrate-entry entry)
                (error (message "Zotra failed: %S" zot-err)))))
        (error (message "Entry update failed for %s: %S"
                        (elfeed-entry-title entry) err))))
    (elfeed-db-save)
    (elfeed-summary--refresh-elfeed-ui)
    (message "Batch summary processing finished")))


;; ── High-score automatic summarization ──────────────────────────────────
;; Ported from the former `my-feed' layer: whenever feeds are updated,
;; fetch AI summaries for the highest-scoring entries of the last
;; 6 months (requires `elfeed-score' to be installed).

(defun elfeed-summary--db-entries-last-6-months ()
  "Return elfeed entries from the last 6 months."
  (elfeed-db-ensure)
  (let* ((six-months-seconds (* 183 24 3600))
         (cutoff (- (float-time) six-months-seconds))
         entries)
    (maphash
     (lambda (_id entry)
       (when (> (elfeed-entry-date entry) cutoff)
         (push entry entries)))
     elfeed-db-entries)
    entries))

(defun elfeed-summary--biorxiv-entry-p (entry)
  "Return non-nil if ENTRY is tagged bioRxiv."
  (memq 'bioRxiv (elfeed-entry-tags entry)))

(defun elfeed-summary--entry-high-score-p (entry)
  "Return non-nil if ENTRY qualifies for automatic summarization.
Criteria (identical to the former `my-feed' layer):
1. Entries tagged `to-summarize' (without `NO-CONTEXT') always qualify.
2. bioRxiv, news, NO-CONTEXT and already-summarized entries never do.
3. nature/science/cell/else entries qualify above score 200."
  (let* ((score (and (fboundp 'elfeed-score-scoring-get-score-from-entry)
                     (elfeed-score-scoring-get-score-from-entry entry)))
         (tags (elfeed-entry-tags entry))
         (is-biorxiv (memq 'bioRxiv tags))
         (is-news (memq 'news tags))
         (is-nsc (or (memq 'Nature tags)
                     (memq 'Science tags)
                     (memq 'Cell tags)
                     (memq 'Else tags)))
         (has-summarized (memq 'summarized tags))
         (to-summarize (memq 'to-summarize tags))
         (no-context (memq 'NO-CONTEXT tags)))
    (cond
     ((and to-summarize (not no-context)) t)
     ((or is-biorxiv is-news no-context has-summarized) nil)
     (is-nsc (and score (> score 200)))
     (t nil))))

(defun elfeed-summary--summarize-highscore-entries ()
  "Fetch AI summaries for the 10 highest-scoring eligible entries."
  (interactive)
  (let* ((all-entries (elfeed-summary--db-entries-last-6-months))
         (high-entries
          (cl-loop for entry in all-entries
                   when (elfeed-summary--entry-high-score-p entry)
                   collect entry))
         (sorted-high-entries
          (if (fboundp 'elfeed-score-scoring-get-score-from-entry)
              (seq-sort
               (lambda (a b)
                 (> (or (elfeed-score-scoring-get-score-from-entry a) 0)
                    (or (elfeed-score-scoring-get-score-from-entry b) 0)))
               high-entries)
            high-entries)))
    (when sorted-high-entries
      (elfeed-summary-fetch-batch-articles
       (seq-take sorted-high-entries 10)))))

;; Automatically summarize high-score entries after every feed update
(remove-hook 'elfeed-update-init-hook #'elfeed-summary--summarize-highscore-entries)
(remove-hook 'elfeed-update-init-hooks #'elfeed-summary--summarize-highscore-entries)

(defun elfeed-summary--auto-when-idle ()
  "Wait for the feed queue to drain before starting one summary batch."
  (setq elfeed-summary--auto-timer nil)
  (when elfeed-summary-auto-summarize
    (if (or (> (elfeed-queue-count-total) 0)
            (and (processp elfeed-summary--batch-process)
                 (process-live-p elfeed-summary--batch-process)))
        (setq elfeed-summary--auto-timer
              (run-at-time 1 nil #'elfeed-summary--auto-when-idle))
      (when (and (executable-find "node")
                 (stringp elfeed-summary-node-fetch-script)
                 (file-readable-p elfeed-summary-node-fetch-script))
        (condition-case err
            (elfeed-summary--summarize-highscore-entries)
          (error (message "Automatic summary failed: %S" err)))))))

(defun elfeed-summary--schedule-auto (&rest _)
  "Debounce per-feed completion hooks into one post-update task."
  (when elfeed-summary-auto-summarize
    (when (timerp elfeed-summary--auto-timer)
      (cancel-timer elfeed-summary--auto-timer))
    (setq elfeed-summary--auto-timer
          (run-at-time 1 nil #'elfeed-summary--auto-when-idle))))

(add-hook (if (boundp 'elfeed-update-hook) 'elfeed-update-hook 'elfeed-update-hooks)
          #'elfeed-summary--schedule-auto)

(provide 'elfeed-summary-summarize)
;;; elfeed-summary-summarize.el ends here
