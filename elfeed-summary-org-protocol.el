;;; elfeed-summary-org-protocol.el --- Org-protocol handler for elfeed-summary  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (org "9.6") (elfeed "3.5") (helm "3.8"))
;; Keywords: news, paper
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; This module registers an `org-protocol' handler for the custom
;; `elfeed-summary://' link type.  It uses Helm to let you select an
;; Elfeed entry by title, attaches a summary to it, indexes it
;; asynchronously (via `elfeed-summary-db'), and refreshes visible
;; entry buffers.
;;
;; Dependencies:
;;   - `elfeed-summary-db'   → `elfeed-summary-db-index-entry-async'
;;   - The custom helpers `elfeed-tag-1' / `elfeed-untag-1' must be
;;     defined somewhere (e.g., in `elfeed-summary-operations').
;;
;; Usage:
;;   1. Ensure `server-start' is called in Emacs.
;;   2. Load this module:
;;        (require 'elfeed-summary-org-protocol)
;;   3. From an external program, call:
;;        emacsclient "org-protocol://elfeed-summary?url=URL&title=TITLE&summary=SUMMARY"
;;
;;; Code:

(require 'org-protocol)
(require 'helm)
(require 'elfeed-db)            ;; for elfeed-db-entries hash table
(require 'elfeed-show)          ;; for elfeed-show-refresh
(require 'elfeed-summary-utils)


;; ─── declare function ──────────────────────────────────────────────────────;
(declare-function elfeed-summary-db-index-entry-async
                  "elfeed-summary-operations"
                  (entry))

;; ── Register the protocol ────────────────────────────────────────────
(with-eval-after-load 'org-protocol
  (add-to-list 'org-protocol-protocol-alist
               '("elfeed-summary"
                 :protocol "elfeed-summary"
                 :function elfeed-summary--capture)))

;; ── Main capture handler ─────────────────────────────────────────────
(defun elfeed-summary--capture (info)
  "Attach the nonblank summary in INFO to its Elfeed entry."
  (let ((url (plist-get info :url))
        (title (or (plist-get info :title) ""))
        (summary (plist-get info :summary))
        matches entry)
    (unless (and (stringp summary) (not (string-blank-p summary)))
      (user-error "No summary supplied"))
    (elfeed-db-ensure)
    (when (and (stringp url) (not (string-empty-p url)))
      (maphash (lambda (_id candidate)
                 (when (equal url (elfeed-entry-link candidate))
                   (push candidate matches))) elfeed-db-entries))
    (setq entry (if (= (length matches) 1) (car matches)
                  (elfeed-summary--select-entry
                   (replace-regexp-in-string " - ScienceDirect$" ""
                                             (replace-regexp-in-string "|.*$" "" title)))))
    (when entry
      (elfeed-summary--save-summary entry summary)
      (elfeed-summary-db-index-entry-async entry)
      (elfeed-db-save)
      (elfeed-summary--refresh-elfeed-ui)))
  nil)

(provide 'elfeed-summary-org-protocol)
;; Local Variables:
;; comment-column: 0
;; End:
;;; elfeed-summary-org-protocol.el ends here
