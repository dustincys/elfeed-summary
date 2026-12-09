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

(declare-function elfeed-summary--zotra-integrate-entry "elfeed-summary-zotra" (entry))
(declare-function elfeed-summary-db-index-entry-async "elfeed-summary-operations" (entry))
(declare-function json-read-file "json" (file))

(defvar elfeed-summary-fetch-timeout)
(defvar elfeed-summary-node-fetch-script)

(defun elfeed-summary-fetch-batch-articles (entries)
  "Batch fetch summaries for ENTRIES using an external Node.js script.
ENTRIES is a list of Elfeed entry objects.

Interactively, ENTRIES are the marked entries, the active-region
entries, or the entry at point in the current Elfeed buffer.

The script (see `elfeed-summary-node-fetch-script') is called with two
temporary files: one containing a URL per line, the other to receive a
JSON mapping of URL → summary.

After the process finishes, each entry is tagged, its summary is saved,
zotra integration is attempted, and it is queued for async indexing."
  (interactive
   (list (cond ((derived-mode-p 'elfeed-search-mode)
                (elfeed-search-selected))
               ((derived-mode-p 'elfeed-show-mode)
                (list elfeed-show-entry))
               (t (error "Not in an Elfeed buffer")))))
  (let* ((temp-in-file (make-temp-file "elfeed-urls-"))
         (temp-out-file (make-temp-file "elfeed-results-"))
         (proc (start-process "elfeed-fetch-batch" nil
                              "node" elfeed-summary-node-fetch-script
                              temp-in-file temp-out-file)))
    (message "AI summarizing...")
    (message "Input URLs file: %s" temp-in-file)
    (message "Output file: %s" temp-out-file)
    ;; Write URLs to the input file
    (with-temp-file temp-in-file
      (insert (mapconcat #'elfeed-entry-link entries "\n")))
    ;; Store data on the process plist for later use
    (set-process-plist proc
                       (list 'temp-in-file temp-in-file
                             'temp-out-file temp-out-file
                             'entries entries))
    ;; Process sentinel
    (set-process-sentinel
     proc
     (lambda (process event)
       (let ((temp-in-file (process-get process 'temp-in-file))
             (temp-out-file (process-get process 'temp-out-file))
             (entries (process-get process 'entries)))
         (message "Fetch process sentinel: %s" event)
         (when (eq (process-status process) 'exit)
           (ignore-errors (delete-file temp-in-file))
           (if (zerop (process-exit-status process))
               (condition-case err
                   (let* ((json-data (json-read-file temp-out-file))
                          (result-dict (elfeed-summary--parse-json-result json-data)))
                     (dolist (entry entries)
                       (let* ((url (elfeed-entry-link entry))
                              (summary (gethash url result-dict)))
                         (if (and summary (not (string-empty-p summary)))
                             (elfeed-summary--save-summary entry summary)
                           (progn
                             (elfeed-summary--elfeed-tag-1 entry 'NO-CONTEXT)
                             (elfeed-summary--elfeed-untag-1 entry 'to-summarize)))
                         (condition-case zot-err
                             (when (fboundp 'elfeed-summary--zotra-integrate-entry)
                               (elfeed-summary--zotra-integrate-entry entry))
                           (error (message "ZOTRA failed for %s: %s" url zot-err)))
                         (when summary
                           (message "Begin indexing %s..." (elfeed-entry-title entry))
                           (elfeed-summary-db-index-entry-async entry)
                           (message "Indexing %s..." (elfeed-entry-title entry)))))
                     (ignore-errors (delete-file temp-out-file))
                     (message "Batch fetch done!")
                     (elfeed-db-save)
                     (elfeed-summary--refresh-elfeed-ui))
                 (error (message "Update summary failed: %s" err)))
             (progn
               (ignore-errors (delete-file temp-out-file))
               (message "Node.js failed, exit code: %d"
                        (process-exit-status process))))))))
    ;; Set a timeout to kill the process if it hangs
    (run-at-time elfeed-summary-fetch-timeout nil
                 (lambda ()
                   (when (process-live-p proc)
                     (delete-process proc)
                     (ignore-errors (delete-file temp-in-file))
                     (ignore-errors (delete-file temp-out-file))
                     (message "Batch fetch timed out after %d seconds"
                              elfeed-summary-fetch-timeout))))))


;; ── High-score automatic summarization ──────────────────────────────────
;; Ported from the former `my-feed' layer: whenever feeds are updated,
;; fetch AI summaries for the highest-scoring entries of the last
;; 6 months (requires `elfeed-score' to be installed).

(defun elfeed-summary--db-entries-last-6-months ()
  "Return elfeed entries from the last 6 months."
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
                 (> (elfeed-score-scoring-get-score-from-entry a)
                    (elfeed-score-scoring-get-score-from-entry b)))
               high-entries)
            high-entries)))
    (when sorted-high-entries
      (elfeed-summary-fetch-batch-articles
       (seq-take sorted-high-entries 10)))))

;; Automatically summarize high-score entries after every feed update
(add-hook 'elfeed-update-init-hook #'elfeed-summary--summarize-highscore-entries)

(provide 'elfeed-summary-summarize)
;;; elfeed-summary-summarize.el ends here
