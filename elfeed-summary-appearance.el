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

(declare-function elfeed-summary--html-to-text-simple "elfeed-summary-utils" (text))
(declare-function elfeed-show--format-author "elfeed-show" (author))

(defun elfeed-summary--render-show-entry ()
  "Insert the enriched layout of `elfeed-show-entry' into the current buffer.

Shows title, feed, authors, institution, date, DOI, tags, link,
summary, abstract, BibTeX, PDF and simplified HTML content."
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
         (content (elfeed-deref (elfeed-entry-content entry)))
         (content-type (elfeed-entry-content-type entry))
         (feed (elfeed-entry-feed entry))
         (feed-title (elfeed-feed-title feed)))
    (erase-buffer)
    (when title
      (insert (format "TITLE: %s\n\n" (propertize title 'face 'bold))))
    (when feed-title
      (insert (format "Feed: %s\n" feed-title)))
    (when authors
      (insert "Authors: ")
      (dolist (a authors)
        (insert (elfeed-summary--format-author a) ", "))
      (delete-char -2)                 ; remove trailing comma
      (insert "\n"))
    (when institution
      (insert (format "Institution: %s\n" institution)))
    (when date
      (insert (format "Date: %s\n" (format-time-string "%Y-%m-%d" date))))
    (when doi
      (insert (format "DOI: %s\n" doi)))
    (when tags
      (insert (format "Tags: %s\n" (mapconcat #'symbol-name tags ", "))))
    (when link
      (insert (format "Link: %s\n" link)))
    (when summary
      (insert (format "\nSUMMARY:\n%s\n" summary)))
    (when abstract
      (insert (format "\nABSTRACT:\n%s\n" abstract)))
    (when bib
      (insert (format "\nBIBTEX:\n%s\n" bib)))
    (when pdf
      (insert (format "\nPDF:\n%s\n" pdf)))
    (if content
        (if (eq content-type 'html)
            (insert "Content:\n" (elfeed-summary--html-to-text-simple content))
          (insert "Content:\n" content))
      (insert (propertize "(empty)\n" 'face 'italic)))
    (goto-char (point-min))))

(defun elfeed-summary--install-show-refresh-override (&rest _args)
  "Make elfeed-summary's layout the active Elfeed entry renderer.

Three layers, because the original renderer can come back through any
of them:
- the function symbol `elfeed-goodies/show-refresh--plain' is redefined
  by `elfeed-goodies-show-mode.el' whenever that file loads;
- `elfeed-show-refresh-function' (the variable `elfeed-show-refresh'
  actually funcalls) is reset by `elfeed-goodies/setup' whenever it
  runs;
- `elfeed-goodies/setup' itself may be autoloaded and run after us."
  ;; symbol level
  (defalias 'elfeed-goodies/show-refresh--plain
    'elfeed-summary--render-show-entry)
  ;; variable level
  (when (boundp 'elfeed-show-refresh-function)
    (setq elfeed-show-refresh-function #'elfeed-summary--render-show-entry))
  ;; setup level: guard against a later `elfeed-goodies/setup' run
  (unless (advice-member-p #'elfeed-summary--install-show-refresh-override
                           'elfeed-goodies/setup)
    (advice-add 'elfeed-goodies/setup :after
                #'elfeed-summary--install-show-refresh-override)))

;; `elfeed-goodies/show-refresh--plain' is really defined in
;; `elfeed-goodies-show-mode.el' (which `elfeed-goodies.el' requires).
;; That file is loaded lazily - autoloaded via `elfeed-goodies/setup',
;; native-compiled .eln loaded on demand, package refreshes, etc. - and
;; whichever file loads last wins for the same `defun', so any such load
;; after ours would silently restore the original renderer.
;;
;; Re-assert our definition after EVERY load of the defining file and of
;; the main `elfeed-goodies' package file that pulls it in.  Handlers
;; registered with `with-eval-after-load' stay active and run on every
;; later load, so the override is re-installed no matter how often or in
;; what order those files are loaded.
(elfeed-summary--install-show-refresh-override)
(with-eval-after-load 'elfeed-goodies-show-mode
  (elfeed-summary--install-show-refresh-override))
(with-eval-after-load 'elfeed-goodies
  (elfeed-summary--install-show-refresh-override))

(provide 'elfeed-summary-appearance)
;;; elfeed-summary-appearance.el ends here
