;;; elfeed-summary-operations.el --- Cross-module operations for elfeed-summary  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (elfeed "3.5"))
;; Keywords: news
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; This module provides cross-cutting operations used by multiple
;; elfeed-summary sub-modules:
;;   - Zotra integration (delegates to zotra when available)
;;   - Async DB indexing for summary full-text search
;;
;;; Code:

(require 'elfeed)
(require 'json)
(require 'elfeed-summary-utils)


;; ── Zotra integration ──────────────────────────────────────────────────

(declare-function elfeed-summary--zotra-integrate-entry
              "elfeed-summary-zotra"
              (entry))


;; ── Async summary indexing ─────────────────────────────────────────────

(defvar elfeed-summary--index-hash (make-hash-table :test 'equal)
  "Hash table mapping entry IDs to their summary text for fast lookup.")

(defvar elfeed-summary--index-file
  (expand-file-name "elfeed-summary-index.eld" user-emacs-directory)
  "File where the summary index hash is persisted.")

(defun elfeed-summary-db-index-entry-async (entry)
  "Index ENTRY's summary asynchronously for full-text search.
Stores the summary text in `elfeed-summary--index-hash' keyed by
entry ID, without blocking the UI."
  (let ((entry-id (elfeed-entry-id entry))
        (summary (elfeed-meta entry :summary)))
    (when (and entry-id (stringp summary) (not (string-blank-p summary)))
      (puthash entry-id summary elfeed-summary--index-hash)
      (message "Indexed summary for: %s" (elfeed-entry-title entry)))))

(defun elfeed-summary-db-search-summaries (query)
  "Search indexed summaries for QUERY string.
Returns a list of (entry-id . summary) pairs."
  (elfeed-summary--restore-index)
  (let ((results '()))
    (maphash (lambda (id summary)
               (when (string-match-p (regexp-quote query) summary)
                 (push (cons id summary) results)))
             elfeed-summary--index-hash)
    results))

(defun elfeed-summary--persist-index (&rest _args)
  "Save the derived index atomically as data, not executable Lisp."
  (elfeed-summary--restore-index)
  (let* ((target (expand-file-name elfeed-summary--index-file))
         (dir (file-name-directory target))
         (coding-system-for-write 'utf-8-unix)
         temp)
    (make-directory dir t)
    (unwind-protect
        (progn
          (setq temp (make-temp-file (expand-file-name ".elfeed-index-" dir)))
          (with-temp-file temp
            (let ((print-length nil) (print-level nil))
              (prin1 elfeed-summary--index-hash (current-buffer))))
          (rename-file temp target t)
          (setq temp nil))
      (when temp (ignore-errors (delete-file temp))))))

(defun elfeed-summary--restore-index ()
  "Rebuild the derived index from the authoritative Elfeed database."
  (elfeed-db-ensure)
  (let ((index (make-hash-table :test 'equal)))
    (maphash (lambda (id entry)
               (let ((summary (elfeed-meta entry :summary)))
                 (when (and (stringp summary) (not (string-blank-p summary)))
                   (puthash id summary index))))
             elfeed-db-entries)
    (setq elfeed-summary--index-hash index)))

;; Persist index whenever elfeed saves its database
(defun elfeed-summary--persist-index-safely (&rest _args)
  "Persist the auxiliary index without breaking Elfeed's database save."
  (condition-case err
      (elfeed-summary--persist-index)
    (error (message "Could not persist summary index: %S" err))))

(advice-remove 'elfeed-db-save #'elfeed-summary--persist-index)
(advice-add 'elfeed-db-save :after #'elfeed-summary--persist-index-safely)



(provide 'elfeed-summary-operations)
;;; elfeed-summary-operations.el ends here
