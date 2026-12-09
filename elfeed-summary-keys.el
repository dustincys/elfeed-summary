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

;; Use actual buffer-local minor modes: they take precedence over the major
;; mode map without mutating it.  Turning the global mode off restores keys.
(defun elfeed-summary--effective-map (map)
  "Return MAP, optionally wrapped in the configured prefix."
  (if elfeed-summary-keymap-prefix
      (let ((parent (make-sparse-keymap)))
        (define-key parent (if (stringp elfeed-summary-keymap-prefix)
                               (kbd elfeed-summary-keymap-prefix)
                             elfeed-summary-keymap-prefix) map)
        parent)
    map))

(define-minor-mode elfeed-summary--search-bindings-mode
  "Enable summary commands locally in search buffers."
  :init-value nil :lighter nil
  :keymap (elfeed-summary--effective-map elfeed-summary-search-mode-map))

(define-minor-mode elfeed-summary--show-bindings-mode
  "Enable summary commands locally in article buffers."
  :init-value nil :lighter nil
  :keymap (elfeed-summary--effective-map elfeed-summary-show-mode-map))

(defun elfeed-summary--setup-search-keymap ()
  (elfeed-summary--search-bindings-mode 1))

(defun elfeed-summary--setup-show-keymap ()
  (elfeed-summary--show-bindings-mode 1))

;;;###autoload
(define-minor-mode elfeed-summary-mode
  "Enable summary keybindings in existing and future Elfeed buffers."
  :global t :lighter " ES"
  (if elfeed-summary-mode
      (progn
        (add-hook 'elfeed-search-mode-hook #'elfeed-summary--setup-search-keymap)
        (add-hook 'elfeed-show-mode-hook #'elfeed-summary--setup-show-keymap))
    (remove-hook 'elfeed-search-mode-hook #'elfeed-summary--setup-search-keymap)
    (remove-hook 'elfeed-show-mode-hook #'elfeed-summary--setup-show-keymap))
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (cond
       ((derived-mode-p 'elfeed-search-mode)
        (elfeed-summary--search-bindings-mode (if elfeed-summary-mode 1 -1)))
       ((derived-mode-p 'elfeed-show-mode)
        (elfeed-summary--show-bindings-mode (if elfeed-summary-mode 1 -1)))))))

(provide 'elfeed-summary-keys)
;;; elfeed-summary-keys.el ends here
