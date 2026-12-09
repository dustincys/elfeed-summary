;;; elfeed-summary-zotra.el --- Zotra integration for elfeed-summary  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (elfeed "3.5"))
;; Keywords: news
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; This module integrates Zotra (Zotero Reference Aggregator) with
;; Elfeed entries.  It provides functions to:
;;   - Create BibTeX entries via Zotra
;;   - Link Zotero PDF/BibTeX to Elfeed entries
;;   - Write BibTeX for the current entry (hook for zotra)
;;
;; Usage:
;;   (require 'elfeed-summary-zotra)
;;
;;; Code:

(require 'elfeed)
(require 'elfeed-summary-utils)
(require 'bibtex)

(declare-function zotra-add-entry "zotra" (url))
(declare-function zotra-after-get-bibtex-entry-hook "zotra")
(declare-function elfeed-summary--zotero-helm-return-data "elfeed-summary-zotero" (&optional default-input))

(defvar bibtex-completion-bibliography nil
  "Path (or list of paths) to the user's BibTeX file(s).
Defined by the `bibtex-completion' package; declared here so this
module byte-compiles without it installed.")

(defvar zotra-after-get-bibtex-entry-hook nil
  "Hook run after Zotra fetches a BibTeX entry.")

(defvar elfeed-summary--current-elfeed-entry nil
  "Holds the Elfeed entry while ZotRA creates a bibtex entry.")

(defun elfeed-summary--write-bibtex-for-current-entry ()
  "Write BibTeX for the current Elfeed entry.
Intended for use as a hook in `zotra-after-get-bibtex-entry-hook'."
  (when (bound-and-true-p elfeed-summary--current-elfeed-entry)
    (save-excursion
      (bibtex-beginning-of-entry)
      (let* ((entry (bibtex-parse-entry t))
             (key (cdr (assoc "=key=" entry)))
             (abstract (cdr (assoc "abstract" entry)))
             (doi (cdr (assoc "doi" entry)))
             (beg (save-excursion
                    (bibtex-beginning-of-entry)
                    (point)))
             (end (save-excursion
                    (bibtex-end-of-entry)
                    (point)))
             (full-bibtex (buffer-substring-no-properties beg end)))
        (let ((target elfeed-summary--current-elfeed-entry))
          (when key
            (elfeed-meta--put target :bibkey key))
          (when full-bibtex
            (elfeed-meta--put target :bib full-bibtex)
            (elfeed-summary--elfeed-tag-1 target 'bib))
          (when abstract
            (elfeed-meta--put target :abstract abstract))
          (when doi
            (elfeed-meta--put target :doi doi))
          (message "BibTeX saved for: %s" (elfeed-entry-title target)))))))


(defun elfeed-summary--zotra-integrate-entry (&optional entry)
  "Create BibTeX, download PDF, and attach metadata to Elfeed ENTRY.
If ENTRY is nil, use the current Elfeed entry.
This is the main entry point called from `elfeed-summary-operations'."
  (interactive)
  (setq entry (or entry (elfeed-summary--get-current-entry)))
  (if (fboundp 'zotra-add-entry)
      (let* ((elfeed-summary--current-elfeed-entry entry)
             (zotra-after-get-bibtex-entry-hook
              (append zotra-after-get-bibtex-entry-hook
                      '(elfeed-summary--write-bibtex-for-current-entry))))
        ;; call ZotRA → triggers hook
        (zotra-add-entry (elfeed-entry-link entry)))
    (message "Zotra not installed; skipping integration for %s"
             (elfeed-entry-title entry))))


(defun elfeed-summary--zotra-integrate-entry-from-zotero (entry)
  "Link Zotero PDF/BibTeX to Elfeed Entry.
Renames PDF based on sanitized Elfeed ID."
  (interactive (list (elfeed-summary--get-current-entry)))
  (unless entry (error "No Elfeed entry selected"))

  (let* ((title (elfeed-entry-title entry))
         (clean-title (replace-regexp-in-string "|.*$" "" title)) ;; remove suffix
         (clean-title (replace-regexp-in-string " - ScienceDirect$" "" clean-title))
         (selection (if (fboundp 'elfeed-summary--zotero-helm-return-data)
                        (elfeed-summary--zotero-helm-return-data clean-title)
                      (error "Zotero integration not available"))))

    (if (not selection)
        (message "Integration cancelled.")

      (let* ((bibtex-str (car selection))
             (source-pdf (cdr selection))

             ;; Extract BibTeX Key
             (bib-key (if (string-match "@[^\\{]+\{\\([^,]+\\)," bibtex-str)
                          (match-string 1 bibtex-str)
                        (error "No BibTeX Key found")))

             (bib-file (if (listp bibtex-completion-bibliography)
                           (car bibtex-completion-bibliography)
                         bibtex-completion-bibliography)))


        (unless (and (stringp bib-file) (not (string-blank-p bib-file)))
          (user-error "Configure bibtex-completion-bibliography first"))
        (let ((case-fold-search nil))
          (with-temp-buffer
            (when (file-exists-p bib-file) (insert-file-contents bib-file))
            (goto-char (point-min))
            (unless (re-search-forward
                     (concat "@[[:alpha:]]+[[:space:]]*[{(][[:space:]]*"
                             (regexp-quote (string-trim bib-key))
                             "[[:space:]]*,") nil t)
              (erase-buffer)
              (insert "\n" bibtex-str "\n")
              (append-to-file (point-min) (point-max) bib-file))))

        ;; Update Elfeed Metadata
        (when bibtex-str
          (elfeed-meta--put entry :bibkey bib-key)
          (elfeed-meta--put entry :bib bibtex-str)
          (elfeed-summary--elfeed-tag-1 entry 'bib))

        (when source-pdf
          (elfeed-meta--put entry :pdf source-pdf)
          (elfeed-summary--elfeed-tag-1 entry 'pdf))

        ;; Refresh UI
        (elfeed-summary--refresh-elfeed-ui)
        (elfeed-db-save)
        (message "Linked! File: %s" source-pdf)))))


(provide 'elfeed-summary-zotra)
;;; elfeed-summary-zotra.el ends here
