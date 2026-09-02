;;; elfeed-summary-keys.el --- Keybindings for elfeed-summary  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (elfeed "3.5"))
;; Keywords: news
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; This module defines the keybindings for elfeed-summary commands.
;; Bindings are attached to `elfeed-search-mode-map' and
;; `elfeed-show-mode-map'.
;;
;; Usage:
;;   (require 'elfeed-summary-keys)
;;
;;; Code:

(require 'elfeed)

(declare-function elfeed-summary--update-entry-info "elfeed-summary-update-entry")
(declare-function elfeed-summary-toggle-to-summarize "elfeed-summary-commands")
(declare-function elfeed-summary-toggle-flagged "elfeed-summary-commands")
(declare-function elfeed-summary-toggle-irrelevant-flagged "elfeed-summary-commands")
(declare-function elfeed-summary-toggle-data "elfeed-summary-commands")
(declare-function elfeed-summary-copy-summary "elfeed-summary-commands")
(declare-function elfeed-summary-download-attachment "elfeed-summary-commands")
(declare-function elfeed-summary-download-attachment-from-zotero "elfeed-summary-commands")
(declare-function elfeed-summary-open-attachment "elfeed-summary-commands")
(declare-function elfeed-summary-edit-summary "elfeed-summary-commands")


(defvar elfeed-summary-keymap-prefix nil
  "Prefix key for elfeed-summary commands.
Set this to a key sequence before loading to customize bindings.")

;; ── Search mode bindings ───────────────────────────────────────────────
;; These match the keybindings of the former `my-feed' Spacemacs layer
;; one-to-one.

(defvar elfeed-summary-search-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "t") #'elfeed-summary-toggle-to-summarize)
    (define-key map (kbd "f") #'elfeed-summary-toggle-flagged)
    (define-key map (kbd "F") #'elfeed-summary-toggle-irrelevant-flagged)
    (define-key map (kbd "d") #'elfeed-summary-toggle-data)
    (define-key map (kbd "Y") #'elfeed-summary-copy-summary)
    (define-key map (kbd "D") #'elfeed-summary-download-attachment)
    (define-key map (kbd "Z") #'elfeed-summary-download-attachment-from-zotero)
    (define-key map (kbd "a") #'elfeed-summary-open-attachment)
    (define-key map (kbd "U") #'elfeed-summary--update-entry-info)
    map)
  "Keymap for elfeed-summary commands in `elfeed-search-mode'.")

;; ── Show mode bindings ─────────────────────────────────────────────────

(defvar elfeed-summary-show-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "Y") #'elfeed-summary-copy-summary)
    (define-key map (kbd "D") #'elfeed-summary-download-attachment)
    (define-key map (kbd "Z") #'elfeed-summary-download-attachment-from-zotero)
    (define-key map (kbd "a") #'elfeed-summary-open-attachment)
    (define-key map (kbd "e") #'elfeed-summary-edit-summary)
    (define-key map (kbd "U") #'elfeed-summary--update-entry-info)
    map)
  "Keymap for elfeed-summary commands in `elfeed-show-mode'.")

;; ── Hook functions (named so remove-hook can find them) ────────────────

(defun elfeed-summary--setup-search-keymap ()
  "Give elfeed-summary search bindings priority in the current buffer."
  (use-local-map
   (make-composed-keymap
    (list elfeed-summary-search-mode-map (current-local-map)))))

(defun elfeed-summary--setup-show-keymap ()
  "Give elfeed-summary show bindings priority in the current buffer."
  (use-local-map
   (make-composed-keymap
    (list elfeed-summary-show-mode-map (current-local-map)))))

;; ── Minor mode for enabling bindings ───────────────────────────────────

;;;###autoload
(define-minor-mode elfeed-summary-mode
  "Minor mode for elfeed-summary keybindings.
When enabled, adds summary-related commands to Elfeed buffers."
  :global t
  :lighter " ES"
  :group 'elfeed-summary
  (if elfeed-summary-mode
      (progn
        (add-hook 'elfeed-search-mode-hook
                  #'elfeed-summary--setup-search-keymap)
        (add-hook 'elfeed-show-mode-hook
                  #'elfeed-summary--setup-show-keymap))
    (remove-hook 'elfeed-search-mode-hook
                 #'elfeed-summary--setup-search-keymap)
    (remove-hook 'elfeed-show-mode-hook
                 #'elfeed-summary--setup-show-keymap)))


(provide 'elfeed-summary-keys)
;;; elfeed-summary-keys.el ends here
