;;; elfeed-summary-utils.el --- Common utility functions for elfeed-summary  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (elfeed "3.5"))
;; Keywords: news, tools
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; This module collects helper functions used throughout the
;; `elfeed-summary' package.  They cover:
;;   - String cleaning and HTML stripping
;;   - Safe metadata access
;;   - Tag checking
;;   - Date formatting
;;   - Temporary file helpers
;;
;; Usage:
;;   (require 'elfeed-summary-utils)
;;
;;; Code:

(require 'elfeed)
(require 'cl-lib)
(require 'subr-x)
(require 'seq)
(require 'json)
(require 'url)
(require 'xml)
(require 'iso8601)
(require 'helm)


;; elfeed utilities ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;


(defun elfeed-summary--parse-json-result (json-data)
  "Convert an array of URL/summary records or an object into a hash table."
  (let ((hash (make-hash-table :test 'equal)))
    (cond
     ((hash-table-p json-data)
      (maphash (lambda (url summary)
                 (when (and (stringp url) (stringp summary))
                   (puthash url summary hash)))
               json-data))
     ((vectorp json-data)
      (seq-doseq (item json-data)
        (when (or (hash-table-p item) (listp item))
          (let ((url (if (hash-table-p item) (gethash "url" item)
                       (alist-get 'url item)))
                (summary (if (hash-table-p item) (gethash "summary" item)
                           (alist-get 'summary item))))
            (when (and (stringp url) (stringp summary))
              (puthash url summary hash))))))
     (t (error "Expected a JSON object or array of summary records")))
    hash))



;; elfeed entry operation ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defun elfeed-summary--search-entries ()
  "Return entries in the active Elfeed search results."
  (unless (derived-mode-p 'elfeed-search-mode)
    (user-error "Not in an Elfeed search buffer"))
  (append elfeed-search-entries nil))


(defun elfeed-summary--entry-to-string (entry)
  "Format ENTRY into a human-readable string for Helm."
  (let ((title (elfeed-entry-title entry))
        (feed  (elfeed-feed-title (elfeed-entry-feed entry))))
    (format "[%s] %s" feed title)))

(defun elfeed-summary--select-entry (&optional default-input)
  "Select an Elfeed entry using Helm.
DEFAULT-INPUT is a string used to pre‑filter the candidates.
Returns the chosen entry or nil if aborted."
  (elfeed-db-ensure)
  (helm :sources
        (list
         (helm-build-sync-source "Elfeed entries"
           :candidates (mapcar
                        (lambda (e)
                          (cons (elfeed-summary--entry-to-string e) e))
                        (hash-table-values elfeed-db-entries))
           :fuzzy-match t
           :action 'identity))
        :buffer "*helm elfeed*"
        :input (when default-input (string-trim default-input))
        :execute-action-at-once-if-one t))


(defun elfeed-summary--get-current-entry ()
  "Return the entry at point or signal a useful user error."
  (or (cond
       ((derived-mode-p 'elfeed-show-mode) elfeed-show-entry)
       ((derived-mode-p 'elfeed-search-mode)
        (elfeed-search-selected :ignore-region)))
      (user-error "No Elfeed entry at point")))


;; ── Tagging helpers (moved here from `elfeed-summary-org-protocol') ──

(defun elfeed-summary--elfeed-tag-1 (entry tag)
  "Add TAG to ENTRY without triggering a full DB save."
  (elfeed-tag entry tag))

(defun elfeed-summary--elfeed-untag-1 (entry tag)
  "Remove TAG from ENTRY without triggering a full DB save."
  (elfeed-untag entry tag))


(defun elfeed-summary--save-summary (entry text)
  "Save TEXT as summary for ENTRY and update the modification timestamp."
  (unless (and (stringp text) (not (string-blank-p text)))
    (user-error "Cannot save an empty summary"))
  (elfeed-summary--elfeed-tag-1 entry 'summarized)
  (elfeed-summary--elfeed-untag-1 entry 'NO-CONTEXT)
  (elfeed-summary--elfeed-untag-1 entry 'to-summarize)
  (elfeed-meta--put entry :summary text)
  (elfeed-meta--put entry :summary-modified-at (float-time)))


;; string operation ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defun elfeed-summary--html-decode-entities (text)
  "Decode common HTML named and numeric entities in TEXT."
  (when (stringp text)
    (let ((result text))
      ;; Named entities
      (dolist (pair '(("&amp;" . "&") ("&lt;" . "<") ("&gt;" . ">")
                      ("&quot;" . "\"") ("&apos;" . "'")
                      ("&rsquo;" . "'") ("&lsquo;" . "'")
                      ("&rdquo;" . "\"") ("&ldquo;" . "\"")
                      ("&mdash;" . "—") ("&ndash;" . "–")
                      ("&hellip;" . "…") ("&nbsp;" . " ")
                      ("&copy;" . "©") ("&reg;" . "®")
                      ("&trade;" . "™") ("&deg;" . "°")))
        (setq result (replace-regexp-in-string (car pair) (cdr pair) result t t)))
      ;; Numeric entities (decimal: &#123; hex: &#x1F4A9;)
      (setq result
            (replace-regexp-in-string
             "&#\\([0-9]+\\);"
             (lambda (m) (char-to-string (string-to-number (match-string 1 m))))
             result t t))
      (setq result
            (replace-regexp-in-string
             "&#[xX]\\([0-9a-fA-F]+\\);"
             (lambda (m) (char-to-string (string-to-number (match-string 1 m) 16)))
             result t t))
      result)))

(defun elfeed-summary--html-to-text-simple (html)
  "Convert HTML to single-line text by stripping tags and decoding entities."
  (elfeed-summary--html-decode-entities
   (replace-regexp-in-string
    "^ *\\| *$" ""
    (replace-regexp-in-string
     "[ \t\n]+" " "
     (replace-regexp-in-string
      "<[^>]+>" "" html)))))


(defun elfeed-summary--extract-biorxiv-doi (url)
  "Extract clean bioRxiv DOI from URL."
  (when (and url
             (string-match
              "10\\.[0-9]+/[A-Za-z0-9._;()/:-]+"
              url))
    (let ((doi (match-string 0 url)))
      ;; remove trailing v1/v2/v3...
      (replace-regexp-in-string
       "v[0-9]+$"
       ""
       doi))))

(defun elfeed-summary--pubmed-url-to-pmid (url)
  (when (stringp url)
    (when
        (string-match
         "pubmed\\.ncbi\\.nlm\\.nih\\.gov/\\([0-9]+\\)"
         url)
      (match-string 1 url))))

(defun elfeed-summary--science-url-to-doi (url)
  (when (stringp url)
    (when
        (string-match
         "science\\.org/doi/\\(?:full/\\|abs/\\)?\\([^?]+\\)"
         url)
      (match-string 1 url))))


;; url operations ;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defun elfeed-summary--skip-http-headers ()
  "Move point to the HTTP response body or signal an error."
  (goto-char (point-min))
  (when (and (boundp 'url-http-response-status)
             (integerp url-http-response-status)
             (not (<= 200 url-http-response-status 299)))
    (error "HTTP request failed (status %s)" url-http-response-status))
  (unless (re-search-forward "\r?\n\r?\n" nil t)
    (error "HTTP response has no header terminator")))

(defun elfeed-summary--http-get-json (url)
  "Retrieve JSON from URL and always release its response buffer."
  (elfeed-summary--http-get url
                            (lambda ()
                              (json-parse-buffer :object-type 'alist
                                                 :array-type 'list))))

(defun elfeed-summary--http-get (url parser)
  "Retrieve URL and call PARSER in its response body."
  (let ((buffer (url-retrieve-synchronously url t t 30)))
    (unless (buffer-live-p buffer)
      (error "HTTP retrieval failed"))
    (unwind-protect
        (with-current-buffer buffer
          (elfeed-summary--skip-http-headers)
          (funcall parser))
      (kill-buffer buffer))))

(defun elfeed-summary--http-get-xml (url)
  "Retrieve XML from URL and always release its response buffer."
  (elfeed-summary--http-get url
                            (lambda () (libxml-parse-xml-region (point) (point-max)))))

(defun elfeed-summary--xml-get-children (node tag)
  (seq-filter
   (lambda (x)
     (and (listp x)
          (eq (car x) tag)))
   (xml-node-children node)))

(defun elfeed-summary--xml-first-child (node tag)
  (car
   (elfeed-summary--xml-get-children node tag)))

(defun elfeed-summary--xml-node-text (node)
  (when node
    (string-trim
     (mapconcat
      (lambda (x)
        (cond
         ((stringp x) x)
         ((listp x)
          (elfeed-summary--xml-node-text x))
         (t "")))
      (xml-node-children node)
      ""))))

(defun elfeed-summary--xml-path (node &rest tags)
  (seq-reduce
   (lambda (n tag)
     (when n
       (elfeed-summary--xml-first-child n tag)))
   tags
   node))

;; ─── time string operation ─────────────────────────────────────────────────;

(defun elfeed-summary--parse-rdf-date (date-str)
  "Parse DATE-STR into an Emacs time value, or nil on failure."
  (when (stringp date-str)
    (or (ignore-errors (encode-time (iso8601-parse date-str)))
        (ignore-errors
          (let ((parsed (parse-time-string date-str)))
            (when (nth 5 parsed) (encode-time parsed)))))))



;; ─── UI refresh ────────────────────────────────────────────────────────────;

(defun elfeed-summary--refresh-elfeed-ui ()
  "Refresh live Elfeed search and show buffers."
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (cond
       ((derived-mode-p 'elfeed-search-mode) (elfeed-search-update :force))
       ((and (derived-mode-p 'elfeed-show-mode) elfeed-show-entry)
        (elfeed-show-refresh))))))

(defun elfeed-summary--author-name (author)
  "Extract an author name from an Elfeed plist or legacy record."
  (or (cond
       ((stringp author) author)
       ((and (consp author) (keywordp (car author))) (plist-get author :name))
       ((and (consp author) (eq (car author) 'name)) (cadr author))
       ((and (consp author) (consp (car author))) (alist-get 'name author)))
      ""))

(defun elfeed-summary--format-author (author)
  "Render upstream and historical author records safely."
  (if (and (consp author) (keywordp (car author)))
      (elfeed-show--format-author author)
    (elfeed-summary--author-name author)))

(provide 'elfeed-summary-utils)
;; Local Variables:
;; comment-column: 0
;; End:
;;; elfeed-summary-utils.el ends here
