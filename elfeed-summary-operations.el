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
  (expand-file-name "elfeed-summary-index.el" user-emacs-directory)
  "File where the summary index hash is persisted.")

(defun elfeed-summary-db-index-entry-async (entry)
  "Index ENTRY's summary asynchronously for full-text search.
Stores the summary text in `elfeed-summary--index-hash' keyed by
entry ID, without blocking the UI."
  (let ((entry-id (elfeed-entry-id entry))
        (summary (elfeed-meta entry :summary)))
    (when (and entry-id summary (not (string-empty-p summary)))
      (puthash entry-id summary elfeed-summary--index-hash)
      (message "Indexed summary for: %s" (elfeed-entry-title entry)))))

(defun elfeed-summary-db-search-summaries (query)
  "Search indexed summaries for QUERY string.
Returns a list of (entry-id . summary) pairs."
  (let ((results '()))
    (maphash (lambda (id summary)
               (when (string-match-p (regexp-quote query) summary)
                 (push (cons id summary) results)))
             elfeed-summary--index-hash)
    results))

(defun elfeed-summary--persist-index ()
  "Save the in-memory summary index to disk."
  (with-temp-file elfeed-summary--index-file
    (insert ";;; elfeed-summary index — auto-generated\n")
    (insert "(setq elfeed-summary--index-hash (make-hash-table :test 'equal))\n")
    (maphash (lambda (id summary)
               (insert (format "(puthash %S %S elfeed-summary--index-hash)\n"
                               id summary)))
             elfeed-summary--index-hash))
  (message "elfeed-summary: index persisted (%d entries)"
           (hash-table-count elfeed-summary--index-hash)))

(defun elfeed-summary--restore-index ()
  "Restore the summary index from disk."
  (when (file-exists-p elfeed-summary--index-file)
    (condition-case err
        (progn
          (load elfeed-summary--index-file t)
          (message "elfeed-summary: index restored (%d entries)"
                   (hash-table-count elfeed-summary--index-hash)))
      (error (message "elfeed-summary: failed to restore index: %s" err)
             (setq elfeed-summary--index-hash (make-hash-table :test 'equal))))))

;; Persist index whenever elfeed saves its database
(advice-add 'elfeed-db-save :after #'elfeed-summary--persist-index)



(provide 'elfeed-summary-operations)
;;; elfeed-summary-operations.el ends here
