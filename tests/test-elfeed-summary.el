;;; test-elfeed-summary.el --- Unit tests for elfeed-summary  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Keywords: news, test
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; Self-contained unit tests for elfeed-summary pure utility functions.
;; No external dependencies required (does not need elfeed, helm, etc.).
;;
;; Run with:
;;   emacs -batch -l tests/test-elfeed-summary.el -f ert-run-tests-batch-and-exit
;;
;; Or interactively: M-x ert RET t

;;; Code:

(require 'ert)

;; ── Inline copies of the pure functions under test ──────────────────────
;; These are exact copies from the source files so tests exercise the
;; same logic without pulling in the full dependency chain.

(defun test--html-decode-entities (text)
  "Decode common HTML named and numeric entities in TEXT."
  (when (stringp text)
    (let ((result text))
      (dolist (pair '(("&amp;" . "&") ("&lt;" . "<") ("&gt;" . ">")
                      ("&quot;" . "\"") ("&apos;" . "'")
                      ("&rsquo;" . "'") ("&lsquo;" . "'")
                      ("&rdquo;" . "\"") ("&ldquo;" . "\"")
                      ("&mdash;" . "—") ("&ndash;" . "–")
                      ("&hellip;" . "…") ("&nbsp;" . " ")
                      ("&copy;" . "©") ("&reg;" . "®")
                      ("&trade;" . "™") ("&deg;" . "°")))
        (setq result (replace-regexp-in-string (car pair) (cdr pair) result t t)))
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

(defun test--html-to-text-simple (html)
  "Convert HTML to single-line text by stripping tags and decoding entities."
  (test--html-decode-entities
   (replace-regexp-in-string
    "^ *\\| *$" ""
    (replace-regexp-in-string
     "[ \t\n]+" " "
     (replace-regexp-in-string
      "<[^>]+>" "" html)))))

(defun test--latex-escape (text)
  "Escape LaTeX special characters in TEXT."
  (when (stringp text)
    (let ((result text))
      (dolist (pair '(("\\" . "\\\\textbackslash{}")
                      ("&" . "\\&")
                      ("%" . "\\%")
                      ("$" . "\\$")
                      ("#" . "\\#")
                      ("_" . "\\_")
                      ("{" . "\\{")
                      ("}" . "\\}")
                      ("~" . "\\textasciitilde{}")
                      ("^" . "\\textasciicircum{}")))
        (setq result (replace-regexp-in-string
                      (regexp-quote (car pair))
                      (cdr pair)
                      result t t)))
      result)))

(defun test--extract-biorxiv-doi (url)
  "Extract clean bioRxiv DOI from URL."
  (when (and url
             (string-match
              "10\\.[0-9]+/[A-Za-z0-9._;()/:-]+"
              url))
    (let ((doi (match-string 0 url)))
      (replace-regexp-in-string "v[0-9]+$" "" doi))))

(defun test--pubmed-url-to-pmid (url)
  "Extract PMID from PubMed URL."
  (when (stringp url)
    (when (string-match "pubmed\\.ncbi\\.nlm\\.nih\\.gov/\\([0-9]+\\)" url)
      (match-string 1 url))))

(defun test--science-url-to-doi (url)
  "Extract DOI from Science website URL."
  (when (stringp url)
    (when (string-match "science\\.org/doi/\\(?:full/\\|abs/\\)?\\([^?]+\\)" url)
      (match-string 1 url))))

(defun test--parse-rdf-date (date-str)
  "Try to parse DATE-STR as ISO 8601 or fallback."
  (when (stringp date-str)
    (condition-case nil
        (if (fboundp 'iso8601-parse-string)
            (let ((time (iso8601-parse-string date-str)))
              (encode-time (decoded-time-add time (make-decoded-time))))
          (let ((parsed (parse-time-string date-str)))
            (when (car parsed)
              (encode-time parsed))))
      (error nil))))

;; ── HTML entity decoding ────────────────────────────────────────────────

(ert-deftest test-html-decode-named-entities ()
  "Named HTML entities should be decoded correctly."
  (should (string= (test--html-decode-entities "foo&amp;bar") "foo&bar"))
  (should (string= (test--html-decode-entities "a&lt;b&gt;c") "a<b>c"))
  (should (string= (test--html-decode-entities "&quot;hello&quot;") "\"hello\""))
  (should (string= (test--html-decode-entities "it&apos;s") "it's"))
  (should (string= (test--html-decode-entities "&mdash;") "—"))
  (should (string= (test--html-decode-entities "&nbsp; ") "  ")))

(ert-deftest test-html-decode-numeric-entities ()
  "Numeric HTML entities (decimal and hex) should be decoded."
  (should (string= (test--html-decode-entities "&#60;") "<"))
  (should (string= (test--html-decode-entities "&#x3E;") ">"))
  (should (string= (test--html-decode-entities "&#x27;") "'")))

(ert-deftest test-html-decode-nil-input ()
  "Should handle nil input gracefully."
  (should (null (test--html-decode-entities nil))))

;; ── HTML to text ────────────────────────────────────────────────────────

(ert-deftest test-html-to-text-strips-tags ()
  "HTML tags should be stripped and entities decoded."
  (should (string= (test--html-to-text-simple "<p>Hello World</p>")
                   "Hello World"))
  (should (string= (test--html-to-text-simple
                    "<div>First</div> <span>Second</span>")
                   "First Second"))
  (should (string= (test--html-to-text-simple
                    "<p>It&rsquo;s &amp; it&rsquo;s</p>")
                   "It's & it's")))

(ert-deftest test-html-to-text-collapses-whitespace ()
  "Multiple whitespace characters should collapse to a single space."
  (should (string= (test--html-to-text-simple
                    "<p>Line  one\n\ntwo\tthree</p>")
                   "Line one two three")))

;; ── LaTeX escaping ──────────────────────────────────────────────────────

(ert-deftest test-latex-escape-ampersand ()
  "Ampersand should be escaped."
  (should (string= (test--latex-escape "A & B") "A \\& B")))

(ert-deftest test-latex-escape-percent ()
  "Percent sign should be escaped."
  (should (string= (test--latex-escape "100% done") "100\\% done")))

(ert-deftest test-latex-escape-underscore ()
  "Underscore should be escaped."
  (should (string= (test--latex-escape "foo_bar") "foo\\_bar")))

(ert-deftest test-latex-escape-braces ()
  "Curly braces should be escaped."
  (should (string= (test--latex-escape "{key}") "\\{key\\}")))

(ert-deftest test-latex-escape-combined ()
  "Multiple special characters should all be escaped."
  (should (string= (test--latex-escape "Price: $50 (100%) #1")
                   "Price: \\$50 (100\\%) \\#1")))

(ert-deftest test-latex-escape-nil-input ()
  "Should handle nil input gracefully."
  (should (null (test--latex-escape nil))))

;; ── DOI extraction ──────────────────────────────────────────────────────

(ert-deftest test-extract-biorxiv-doi ()
  "Should extract clean DOI from bioRxiv URL."
  (should (string= (test--extract-biorxiv-doi
                    "https://www.biorxiv.org/content/10.1101/2024.01.01.123456v1")
                   "10.1101/2024.01.01.123456"))
  (should (string= (test--extract-biorxiv-doi
                    "https://www.biorxiv.org/content/10.1101/2024.01.01.123456v2")
                   "10.1101/2024.01.01.123456")))

(ert-deftest test-extract-biorxiv-doi-no-match ()
  "Should return nil for non-bioRxiv URLs."
  (should (null (test--extract-biorxiv-doi "https://example.com/paper")))
  (should (null (test--extract-biorxiv-doi nil))))

;; ── PubMed URL parsing ──────────────────────────────────────────────────

(ert-deftest test-pubmed-url-to-pmid ()
  "Should extract PMID from PubMed URL."
  (should (string= (test--pubmed-url-to-pmid
                    "https://pubmed.ncbi.nlm.nih.gov/12345678/")
                   "12345678"))
  (should (string= (test--pubmed-url-to-pmid
                    "http://pubmed.ncbi.nlm.nih.gov/99999999")
                   "99999999")))

(ert-deftest test-pubmed-url-to-pmid-no-match ()
  "Should return nil for non-PubMed URLs."
  (should (null (test--pubmed-url-to-pmid "https://example.com/paper")))
  (should (null (test--pubmed-url-to-pmid nil))))

;; ── Science URL DOI extraction ──────────────────────────────────────────

(ert-deftest test-science-url-to-doi ()
  "Should extract DOI from Science website URL."
  (should (string= (test--science-url-to-doi
                    "https://www.science.org/doi/10.1126/science.abc1234")
                   "10.1126/science.abc1234"))
  (should (string= (test--science-url-to-doi
                    "https://www.science.org/doi/full/10.1126/science.abc1234")
                   "10.1126/science.abc1234"))
  (should (string= (test--science-url-to-doi
                    "https://www.science.org/doi/abs/10.1126/science.abc1234?key=value")
                   "10.1126/science.abc1234")))

(ert-deftest test-science-url-to-doi-no-match ()
  "Should return nil for non-Science URLs."
  (should (null (test--science-url-to-doi "https://example.com/paper")))
  (should (null (test--science-url-to-doi nil))))

;; ── RDF date parsing ────────────────────────────────────────────────────

(ert-deftest test-parse-rdf-date-iso8601 ()
  "Should parse an ISO 8601 datetime string to a time value."
  (let ((time (test--parse-rdf-date "2024-01-15T12:00:00Z")))
    (should time)))

(ert-deftest test-parse-rdf-date-nil ()
  "Should return nil for nil input."
  (should (null (test--parse-rdf-date nil))))

(ert-deftest test-parse-rdf-date-non-string ()
  "Should return nil for non-string input."
  (should (null (test--parse-rdf-date 42))))

(provide 'test-elfeed-summary)
;;; test-elfeed-summary.el ends here
