;;; elfeed-summary-commands.el --- Interactive commands for elfeed-summary  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (elfeed "3.5"))
;; Keywords: news
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; User-facing interactive commands: tag toggles, copy/edit summary,
;; attachment helpers (ZotRA / Zotero / PDF viewer) and org notes.
;;
;; This module ports the interactive commands of the former Spacemacs
;; private layer `my-feed' (tag toggles, copy-summary, edit-summary,
;; download/open attachment, ...) so that layer can be retired while
;; keeping the same key bindings and M-x entry points.

;;; Code:

(require 'elfeed)
(require 'elfeed-summary-utils)
(require 'subr-x)

(declare-function elfeed-summary--zotra-integrate-entry
                  "elfeed-summary-zotra" (&optional entry))
(declare-function elfeed-summary--zotra-integrate-entry-from-zotero
                  "elfeed-summary-zotra" (entry))
(declare-function elfeed-summary-db-index-entry-async
                  "elfeed-summary-operations" (entry))

;; `org-roam' defines this with its own default; declare it without a
;; value here so referencing it does not clobber org-roam's default.
(defvar org-roam-directory)

;; ── Tag toggles ────────────────────────────────────────────────────────

(defun elfeed-summary-toggle-tag (tag)
  "Toggle TAG on the current Elfeed entry.
TAG is a string; Elfeed stores tags as symbols."
  (interactive "sTag to toggle: ")
  (let* ((entry (elfeed-summary--get-current-entry))
         (tag-symbol (intern tag)))
    (if entry
        (progn
          (if (memq tag-symbol (elfeed-entry-tags entry))
              (elfeed-untag entry tag-symbol)
            (elfeed-tag entry tag-symbol))
          (when (derived-mode-p 'elfeed-search-mode)
            (elfeed-search-update-entry entry))
          (when (derived-mode-p 'elfeed-show-mode)
            (elfeed-show-refresh)))
      (message "No Elfeed entry at point."))))

(defun elfeed-summary-toggle-to-summarize ()
  "Toggle the `to-summarize' tag on the current entry."
  (interactive)
  (elfeed-summary-toggle-tag "to-summarize"))

(defun elfeed-summary-toggle-flagged ()
  "Toggle the `flagged' tag on the current entry."
  (interactive)
  (elfeed-summary-toggle-tag "flagged"))

(defun elfeed-summary-toggle-irrelevant-flagged ()
  "Toggle the `irrelevant-flagged' tag on the current entry."
  (interactive)
  (elfeed-summary-toggle-tag "irrelevant-flagged"))

(defun elfeed-summary-toggle-data ()
  "Toggle the `data' tag on the current entry."
  (interactive)
  (elfeed-summary-toggle-tag "data"))


;; ── Copy summary ───────────────────────────────────────────────────────

(defun elfeed-summary-copy-summary ()
  "Copy a formatted summary block of the current entry to the kill ring."
  (interactive)
  (let* ((entry (elfeed-summary--get-current-entry))
         (title (elfeed-entry-title entry))
         (link (elfeed-entry-link entry))
         (fdate (elfeed-entry-date entry))
         (pdate (format-time-string "%Y-%m-%d %H:%M:%S" (seconds-to-time fdate)))
         (feed-title (elfeed-feed-title (elfeed-entry-feed entry)))
         (authors (elfeed-meta entry :authors))
         (institution (elfeed-meta entry :author_corresponding_institution))
         (summary (elfeed-meta entry :summary)))
    (prog1
        (kill-new
         (format "TITLE:\n\t\t%s\nJOURNAL:\n\t\t%s\nAuthors:\n\t\t%s\nInstitution:\n\t\t%s\nDATE:\n\t\t%s\nURL:\n\t\t%s\n\n%s\n"
                 title
                 feed-title
                 (mapconcat (lambda (author)
                              (elfeed-summary--format-author author))
                            authors ", ")
                 institution
                 pdate
                 link
                 (or summary "")))
      (message "Summary copied!"))))


;; ── Edit summary ───────────────────────────────────────────────────────

(defvar elfeed-summary--summary-edit-buffer "*elfeed-edit-summary*"
  "Name of the buffer used to edit an entry summary.")

(defvar-local elfeed-summary--summary-edit-entry nil
  "Elfeed entry being edited in `elfeed-summary--summary-edit-buffer'.")

(defun elfeed-summary-edit-summary ()
  "Edit current Elfeed entry summary."
  (interactive)
  (let* ((entry (elfeed-summary--get-current-entry))
         (summary (or (elfeed-meta entry :summary)
                      (elfeed-entry-title entry)
                      "")))
    (when-let ((existing (get-buffer elfeed-summary--summary-edit-buffer)))
      (when (with-current-buffer existing (buffer-modified-p))
        (user-error "Save or cancel the existing summary edit first")))
    (with-current-buffer
        (get-buffer-create elfeed-summary--summary-edit-buffer)
      ;; reset buffer
      (erase-buffer)
      (insert summary)
      (goto-char (point-min))
      ;; mode
      (text-mode)
      ;; local state
      (setq-local elfeed-summary--summary-edit-entry entry)
      (set-buffer-modified-p nil)
      ;; local keymap
      (use-local-map
       (copy-keymap text-mode-map))
      (local-set-key
       (kbd "C-c C-c")
       #'elfeed-summary-summary-edit-save)
      (local-set-key
       (kbd "C-c C-k")
       #'elfeed-summary-summary-edit-abort)
      ;; header
      (setq header-line-format
            "Edit summary  |  C-c C-c save  |  C-c C-k cancel")
      ;; create bottom window
      (let ((win (split-window-vertically -12)))
        (set-window-buffer win (current-buffer))
        (select-window win)))))

(defun elfeed-summary-summary-edit-save ()
  "Save edited summary back to Elfeed entry."
  (interactive)
  (unless elfeed-summary--summary-edit-entry
    (error "No elfeed entry associated"))
  (let ((summary
         (string-trim
          (buffer-substring-no-properties
           (point-min)
           (point-max)))))
    (when elfeed-summary--summary-edit-entry
      (elfeed-summary--save-summary elfeed-summary--summary-edit-entry summary)
      (message "Saved summary into entry: %s"
               (elfeed-entry-title elfeed-summary--summary-edit-entry))
      (when summary
        (message "begin Indexing %s..."
                 (elfeed-entry-title elfeed-summary--summary-edit-entry))
        (elfeed-summary-db-index-entry-async elfeed-summary--summary-edit-entry)
        (message "Indexed %s..."
                 (elfeed-entry-title elfeed-summary--summary-edit-entry))))
    ;; persist db
    (elfeed-db-save)
    (message "Elfeed summary updated"))
  (elfeed-summary-close-summary-edit-window)
  ;; refresh search buffer
  (when (get-buffer "*elfeed-search*")
    (with-current-buffer "*elfeed-search*"
      (elfeed-search-update :force)))
  (let ((show-buffer (get-buffer "*elfeed-entry*")))
    (when show-buffer
      (with-current-buffer show-buffer
        (elfeed-show-refresh)))))

(defun elfeed-summary-summary-edit-abort ()
  "Abort summary edit."
  (interactive)
  (message "Edit cancelled")
  (elfeed-summary-close-summary-edit-window))

(defun elfeed-summary-close-summary-edit-window ()
  "Close summary edit window and buffer."
  (when-let ((buf (get-buffer elfeed-summary--summary-edit-buffer)))
    ;; close window if not sole window
    (when-let ((win (get-buffer-window buf)))
      (unless (one-window-p t)
        (delete-window win)))
    ;; kill buffer
    (kill-buffer buf)))


;; ── Attachments (ZotRA / Zotero / PDF viewer) ─────────────────────────

(defun elfeed-summary-download-attachment ()
  "Fetch BibTeX and PDF for the current entry via ZotRA."
  (interactive)
  (when-let ((entry (elfeed-summary--get-current-entry)))
    (elfeed-summary--zotra-integrate-entry entry)))

(defun elfeed-summary-download-attachment-from-zotero ()
  "Link a Zotero PDF/BibTeX attachment to the current entry."
  (interactive)
  (when-let ((entry (elfeed-summary--get-current-entry)))
    (elfeed-summary--zotra-integrate-entry-from-zotero entry)))

(defcustom elfeed-summary-pdf-viewer "okular"
  "Program used by `elfeed-summary-open-attachment'."
  :type 'string
  :group 'elfeed-summary)

(defun elfeed-summary-open-attachment ()
  "Open the PDF attachment of the current Elfeed entry."
  (interactive)
  (let* ((entry (elfeed-summary--get-current-entry))
         (pdf (and entry (elfeed-meta entry :pdf))))
    (cond
     ((null entry)
      (message "No Elfeed entry at point."))
     ((null pdf)
      (message "Entry has no :pdf metadata."))
     (t
      (start-process "open-pdf" nil elfeed-summary-pdf-viewer pdf)))))

(defun elfeed-summary-get-doi-abs-for-all-entries ()
  "For every entry that has a summary but no abstract/bib, run ZotRA.
Interactive batch helper, ported from the former `my-feed' layer."
  (interactive)
  (elfeed-db-ensure)
  (let (entries)
    (maphash
     (lambda (_id entry)
       (let ((summary (elfeed-meta entry :summary))
             (abstract (elfeed-meta entry :abstract))
             (bib (elfeed-meta entry :bib)))
         (when (and
                (not (string-empty-p (string-trim (or summary ""))))
                (or (string-empty-p (string-trim (or abstract "")))
                    (string-empty-p (string-trim (or bib "")))))
           (push entry entries))))
     elfeed-db-entries)
    (dolist (entry entries)
      (message "processing: %s" (elfeed-entry-title entry))
      (condition-case err
          (elfeed-summary--zotra-integrate-entry entry)
        (error
         (message "ignore entry title: %s | reason: %s"
                  (elfeed-entry-title entry)
                  (error-message-string err)))))))


;; ── Append to org notes ────────────────────────────────────────────────

(defcustom elfeed-summary-org-notes-file "20251120123407-elfeed_pdfs.org"
  "Org file (under `org-roam-directory') that receives PDF entries."
  :type 'file
  :group 'elfeed-summary)

(defun elfeed-summary-append-org-entry (org-file entry)
  "Append ENTRY text to ORG-FILE."
  (with-temp-buffer
    (insert entry)
    (write-region (point-min) (point-max) org-file 'append)))

(defun elfeed-summary-elfeed-append-org-entry ()
  "Append the current entry (pdf/bibkey/summary) to the org notes file."
  (interactive)
  (let* ((entry (elfeed-summary--get-current-entry))
         (pdf (and entry (elfeed-meta entry :pdf)))
         (bibkey (and entry (elfeed-meta entry :bibkey)))
         (summary (and entry (elfeed-meta entry :summary))))
    (cond
     ((null entry)
      (message "No Elfeed entry at point."))
     ((null pdf)
      (message "Entry has no :pdf metadata."))
     (t
      (elfeed-summary-append-org-entry
       (file-name-concat org-roam-directory elfeed-summary-org-notes-file)
       (format "* [[file:%s][%s]]\n%s\n\n"
               pdf bibkey (or summary "")))))))

(provide 'elfeed-summary-commands)
;;; elfeed-summary-commands.el ends here
