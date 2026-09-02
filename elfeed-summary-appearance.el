;;; elfeed-summary-appearance.el --- Custom entry display for Elfeed  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (elfeed "3.5") (elfeed-goodies "0.9") (org "9.6"))
;; Keywords: news, paper
;; Commentary:
;; Overrides elfeed-goodies's entry display to include custom
;; metadata (summary, bib, doi, abstract, pdf) and simplified
;; HTML-to-text conversion.
;;
;; Usage:
;;   (require 'elfeed-summary-appearance)
;;   ;; It will automatically override `elfeed-goodies/show-refresh--plain'.

;;; Code:

(require 'elfeed)
(require 'elfeed-goodies)

(defun elfeed-goodies/show-refresh--plain ()
  "Insert Content into Entry show buffer.
Show enriched metadata (title, authors, institution, summary,
bib, doi, abstract, pdf) and simplified HTML content.

The layout mirrors the former Spacemacs private layer `my-feed'
so that switching to `elfeed-summary' does not change the display."
  (interactive)
  (let* ((inhibit-read-only t)
         (entry elfeed-show-entry)
         (title (elfeed-entry-title entry))
         (date (seconds-to-time (elfeed-entry-date entry)))
         (link (elfeed-entry-link entry))
         (authors (elfeed-meta entry :authors))
         (institution (elfeed-meta entry :author_corresponding_institution))
         (summary (elfeed-meta entry :summary))
         (bib (elfeed-meta entry :bib))
         (doi (elfeed-meta entry :doi))
         (abstract (elfeed-meta entry :abstract))
         (pdf (elfeed-meta entry :pdf))
         (tags (elfeed-entry-tags entry))
         (tagsstr (mapconcat #'symbol-name tags ", "))
         (content (elfeed-deref (elfeed-entry-content entry)))
         (content-type (elfeed-entry-content-type entry))
         (feed (elfeed-entry-feed entry))
         (feed-title (elfeed-feed-title feed)))
    (erase-buffer)
    (when title
      (insert (format "TITLE: %s\n\n" title)))
    (when feed-title
      (insert (format "%s\n" feed-title)))
    (when elfeed-show-author
      (when authors
        (insert "Authors: ")
        (dolist (a authors)
          (insert (format "%s, " (elfeed-show--format-author a))))
        (insert "\n")
        (insert (format "Institution: %s" institution))
        (insert "\n")))
    (when date
      (insert (format "Date: %s\n"
                      (format-time-string "%Y-%m-%d" date))))
    (when doi
      (insert (format "DOI: %s\n" doi)))
    (when tags
      (insert (format "Tag: %s\n" tagsstr)))
    (when link
      (insert (format "Link: %s\n" link)))
    (when summary
      (insert (format "\n\n%s\n\n" summary)))
    (when bib
      (insert (format "BiBTeX:\n\n%s\n\n" bib)))
    (when pdf
      (insert (format "PDF:\n\n%s\n\n" pdf)))
    (when abstract
      (insert (format "Abstract:\n\n%s\n\n" abstract)))
    (if content
        (if (eq content-type 'html)
            (progn
              (insert "Content: ")
              (insert (elfeed-summary--html-to-text-simple content)))
          (insert content))
      (insert (propertize "(empty)\n" 'face 'italic)))
    (goto-char (point-min))))

(provide 'elfeed-summary-appearance)
;;; elfeed-summary-appearance.el ends here
