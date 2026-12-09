;;; test-elfeed-summary.el --- Unit tests for elfeed-summary  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Keywords: news, test
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; Tests execute the actual package; install its declared dependencies first.
;;
;; Run with:
;;   emacs --batch -L . -l tests/test-elfeed-summary.el -f ert-run-tests-batch-and-exit
;;
;; Or interactively: M-x ert RET t

;;; Code:

(require 'ert)

(require 'elfeed-summary)
(require 'cl-lib)

;; ── HTML entity decoding ────────────────────────────────────────────────

(ert-deftest test-html-decode-named-entities ()
  "Named HTML entities should be decoded correctly."
  (should (string= (elfeed-summary--html-decode-entities "foo&amp;bar") "foo&bar"))
  (should (string= (elfeed-summary--html-decode-entities "a&lt;b&gt;c") "a<b>c"))
  (should (string= (elfeed-summary--html-decode-entities "&quot;hello&quot;") "\"hello\""))
  (should (string= (elfeed-summary--html-decode-entities "it&apos;s") "it's"))
  (should (string= (elfeed-summary--html-decode-entities "&mdash;") "—"))
  (should (string= (elfeed-summary--html-decode-entities "&nbsp; ") "  ")))

(ert-deftest test-html-decode-numeric-entities ()
  "Numeric HTML entities (decimal and hex) should be decoded."
  (should (string= (elfeed-summary--html-decode-entities "&#60;") "<"))
  (should (string= (elfeed-summary--html-decode-entities "&#x3E;") ">"))
  (should (string= (elfeed-summary--html-decode-entities "&#x27;") "'")))

(ert-deftest test-html-decode-nil-input ()
  "Should handle nil input gracefully."
  (should (null (elfeed-summary--html-decode-entities nil))))

;; ── HTML to text ────────────────────────────────────────────────────────

(ert-deftest test-html-to-text-strips-tags ()
  "HTML tags should be stripped and entities decoded."
  (should (string= (elfeed-summary--html-to-text-simple "<p>Hello World</p>")
                   "Hello World"))
  (should (string= (elfeed-summary--html-to-text-simple
                    "<div>First</div> <span>Second</span>")
                   "First Second"))
  (should (string= (elfeed-summary--html-to-text-simple
                    "<p>It&rsquo;s &amp; it&rsquo;s</p>")
                   "It's & it's")))

(ert-deftest test-html-to-text-collapses-whitespace ()
  "Multiple whitespace characters should collapse to a single space."
  (should (string= (elfeed-summary--html-to-text-simple
                    "<p>Line  one\n\ntwo\tthree</p>")
                   "Line one two three")))

;; ── LaTeX escaping ──────────────────────────────────────────────────────

(ert-deftest test-latex-escape-ampersand ()
  "Ampersand should be escaped."
  (should (string= (elfeed-summary--latex-escape "A & B") "A \\& B")))

(ert-deftest test-latex-escape-percent ()
  "Percent sign should be escaped."
  (should (string= (elfeed-summary--latex-escape "100% done") "100\\% done")))

(ert-deftest test-latex-escape-underscore ()
  "Underscore should be escaped."
  (should (string= (elfeed-summary--latex-escape "foo_bar") "foo\\_bar")))

(ert-deftest test-latex-escape-braces ()
  "Curly braces should be escaped."
  (should (string= (elfeed-summary--latex-escape "{key}") "\\{key\\}")))

(ert-deftest test-latex-escape-combined ()
  "Multiple special characters should all be escaped."
  (should (string= (elfeed-summary--latex-escape "Price: $50 (100%) #1")
                   "Price: \\$50 (100\\%) \\#1")))

(ert-deftest test-latex-escape-nil-input ()
  "Should handle nil input gracefully."
  (should (null (elfeed-summary--latex-escape nil))))

;; ── DOI extraction ──────────────────────────────────────────────────────

(ert-deftest test-extract-biorxiv-doi ()
  "Should extract clean DOI from bioRxiv URL."
  (should (string= (elfeed-summary--extract-biorxiv-doi
                    "https://www.biorxiv.org/content/10.1101/2024.01.01.123456v1")
                   "10.1101/2024.01.01.123456"))
  (should (string= (elfeed-summary--extract-biorxiv-doi
                    "https://www.biorxiv.org/content/10.1101/2024.01.01.123456v2")
                   "10.1101/2024.01.01.123456")))

(ert-deftest test-extract-biorxiv-doi-no-match ()
  "Should return nil for non-bioRxiv URLs."
  (should (null (elfeed-summary--extract-biorxiv-doi "https://example.com/paper")))
  (should (null (elfeed-summary--extract-biorxiv-doi nil))))

;; ── PubMed URL parsing ──────────────────────────────────────────────────

(ert-deftest test-pubmed-url-to-pmid ()
  "Should extract PMID from PubMed URL."
  (should (string= (elfeed-summary--pubmed-url-to-pmid
                    "https://pubmed.ncbi.nlm.nih.gov/12345678/")
                   "12345678"))
  (should (string= (elfeed-summary--pubmed-url-to-pmid
                    "http://pubmed.ncbi.nlm.nih.gov/99999999")
                   "99999999")))

(ert-deftest test-pubmed-url-to-pmid-no-match ()
  "Should return nil for non-PubMed URLs."
  (should (null (elfeed-summary--pubmed-url-to-pmid "https://example.com/paper")))
  (should (null (elfeed-summary--pubmed-url-to-pmid nil))))

;; ── Science URL DOI extraction ──────────────────────────────────────────

(ert-deftest test-science-url-to-doi ()
  "Should extract DOI from Science website URL."
  (should (string= (elfeed-summary--science-url-to-doi
                    "https://www.science.org/doi/10.1126/science.abc1234")
                   "10.1126/science.abc1234"))
  (should (string= (elfeed-summary--science-url-to-doi
                    "https://www.science.org/doi/full/10.1126/science.abc1234")
                   "10.1126/science.abc1234"))
  (should (string= (elfeed-summary--science-url-to-doi
                    "https://www.science.org/doi/abs/10.1126/science.abc1234?key=value")
                   "10.1126/science.abc1234")))

(ert-deftest test-science-url-to-doi-no-match ()
  "Should return nil for non-Science URLs."
  (should (null (elfeed-summary--science-url-to-doi "https://example.com/paper")))
  (should (null (elfeed-summary--science-url-to-doi nil))))

;; ── RDF date parsing ────────────────────────────────────────────────────

(ert-deftest test-parse-rdf-date-iso8601 ()
  "Should parse an ISO 8601 datetime string to a time value."
  (let ((time (elfeed-summary--parse-rdf-date "2024-01-15T12:00:00Z")))
    (should time)))

(ert-deftest test-parse-rdf-date-nil ()
  "Should return nil for nil input."
  (should (null (elfeed-summary--parse-rdf-date nil))))

(ert-deftest test-parse-rdf-date-non-string ()
  "Should return nil for non-string input."
  (should (null (elfeed-summary--parse-rdf-date 42))))

(ert-deftest elfeed-summary-test-json-shapes ()
  (dolist (json '("{\"https://example.org\":\"hello\"}"
                  "[{\"url\":\"https://example.org\",\"summary\":\"hello\"}]"))
    (let ((result (elfeed-summary--parse-json-result
                   (json-parse-string json :object-type 'hash-table))))
      (should (equal "hello" (gethash "https://example.org" result))))))

(ert-deftest elfeed-summary-test-latex-single-pass ()
  (should (equal (elfeed-summary--latex-escape "\\~^")
                 "\\textbackslash{}\\textasciitilde{}\\textasciicircum{}")))

(ert-deftest elfeed-summary-test-command-and-keymaps ()
  (should (commandp 'elfeed-summary-fetch-batch-articles))
  (let ((was-enabled elfeed-summary-mode))
    (unwind-protect
        (with-temp-buffer
          ;; Avoid opening or changing a real database during this test.
          (setq major-mode 'elfeed-search-mode)
          (use-local-map elfeed-search-mode-map)
          (elfeed-summary-mode 1)
          (should (eq (key-binding (kbd "Y")) 'elfeed-summary-copy-summary))
          (elfeed-summary-mode -1)
          (should-not elfeed-summary--search-bindings-mode)
          (should-not (eq (key-binding (kbd "Y")) 'elfeed-summary-copy-summary)))
      (elfeed-summary-mode (if was-enabled 1 -1)))))

(ert-deftest elfeed-summary-test-http-cleanup ()
  (let ((response (generate-new-buffer " *elfeed-test-http*")))
    (with-current-buffer response
      (insert "HTTP/1.1 200 OK\r\n\r\n{\"x\":1}"))
    (cl-letf (((symbol-function 'url-retrieve-synchronously)
               (lambda (&rest _) response)))
      (should (equal 1 (alist-get 'x (elfeed-summary--http-get-json "http://example.org"))))
      (should-not (buffer-live-p response)))))

(ert-deftest elfeed-summary-test-author-compatibility ()
  (dolist (author '((:name "Ada") (name "Ada") ((name . "Ada")) "Ada"))
    (should (equal "Ada" (elfeed-summary--author-name author)))))

(ert-deftest elfeed-summary-test-save-summary-tags ()
  (let ((entry (elfeed-entry--create :id '("feed" . "test")
                                    :title "Test" :date 0
                                    :tags '(to-summarize NO-CONTEXT))))
    (cl-letf (((symbol-function 'elfeed-tag)
               (lambda (e tag) (cl-pushnew tag (elfeed-entry-tags e))))
              ((symbol-function 'elfeed-untag)
               (lambda (e tag) (setf (elfeed-entry-tags e)
                                      (delq tag (elfeed-entry-tags e))))))
      (elfeed-summary--save-summary entry "new summary")
      (should (equal (elfeed-meta entry :summary) "new summary"))
      (should (memq 'summarized (elfeed-entry-tags entry)))
      (should-not (memq 'NO-CONTEXT (elfeed-entry-tags entry)))
      (should-not (memq 'to-summarize (elfeed-entry-tags entry)))
      (should-error (elfeed-summary--save-summary entry " ") :type 'user-error)
      (should (equal (elfeed-meta entry :summary) "new summary")))))

(ert-deftest elfeed-summary-test-http-error-cleanup ()
  (let ((response (generate-new-buffer " *elfeed-http-error*")))
    (with-current-buffer response
      (setq-local url-http-response-status 404)
      (insert "HTTP/1.1 404 Not Found\r\n\r\n{}"))
    (cl-letf (((symbol-function 'url-retrieve-synchronously)
               (lambda (&rest _) response)))
      (should-error (elfeed-summary--http-get-json "https://example.org"))
      (should-not (buffer-live-p response)))))

(ert-deftest elfeed-summary-test-output-mode ()
  (should (equal
           (elfeed-summary--format-entry-output 'bib "T" "D" nil nil nil 0 nil "@article{x,}" nil nil nil)
           "@article{x,}\n\n"))
  (should (equal
           (elfeed-summary--format-entry-output "bib" "T" "D" nil nil nil 0 nil nil nil nil nil)
           "")))

(ert-deftest elfeed-summary-test-auto-summary-queue ()
  (let ((elfeed-summary-auto-summarize t)
        (elfeed-summary--batch-process nil)
        (elfeed-summary--auto-timer nil)
        (elfeed-summary-node-fetch-script "/mock/script.js")
        (pending 2) (called 0) (scheduled 0))
    (cl-letf (((symbol-function 'elfeed-queue-count-total) (lambda () pending))
              ((symbol-function 'run-at-time) (lambda (&rest _) (cl-incf scheduled) nil))
              ((symbol-function 'executable-find) (lambda (&rest _) "/mock/node"))
              ((symbol-function 'file-readable-p) (lambda (&rest _) t))
              ((symbol-function 'elfeed-summary--summarize-highscore-entries)
               (lambda () (cl-incf called))))
      (elfeed-summary--auto-when-idle)
      (should (= scheduled 1))
      (should (= called 0))
      (setq pending 0)
      (elfeed-summary--auto-when-idle)
      (should (= called 1)))))

(ert-deftest elfeed-summary-test-node-input-before-start ()
  "A real, local Node subprocess must see complete input and clean up."
  (skip-unless (executable-find "node"))
  (let* ((script (make-temp-file "elfeed-node-test-" nil ".js"))
         (elfeed-summary-node-fetch-script script)
         (elfeed-summary-fetch-timeout 10)
         (elfeed-summary--batch-process nil)
         (entry (elfeed-entry--create :id '("feed" . "node-test")
                                     :link "https://example.org/a"
                                     :title "Test" :date 0))
         (original-make-temp-file (symbol-function 'make-temp-file))
         temp-files proc result)
    (unwind-protect
        (progn
          (with-temp-file script
            (insert "const fs = require('fs');\n"
                    "const [input, output] = process.argv.slice(2);\n"
                    "const url = fs.readFileSync(input, 'utf8').trim();\n"
                    "if (!url) process.exit(2);\n"
                    "fs.writeFileSync(output, JSON.stringify({[url]: 'ok'}));\n"))
          (cl-letf (((symbol-function 'make-temp-file)
                     (lambda (prefix &rest args)
                       (let ((path (apply original-make-temp-file prefix args)))
                         (when (member prefix '("elfeed-urls-" "elfeed-results-"))
                           (push path temp-files))
                         path)))
                    ((symbol-function 'elfeed-summary--consume-batch)
                     (lambda (file _entries)
                       (with-temp-buffer
                         (insert-file-contents file)
                         (setq result (gethash "https://example.org/a"
                                               (json-parse-buffer :object-type 'hash-table)))))))
            (setq proc (elfeed-summary-fetch-batch-articles (list entry)))
            (let ((deadline (+ (float-time) 8)))
              (while (and (not result) (< (float-time) deadline))
                (accept-process-output proc 0.1)))
            (should (equal result "ok"))
            (should (= (length temp-files) 2))
            (dolist (file temp-files) (should-not (file-exists-p file)))))
      (when (and (processp proc) (process-live-p proc)) (delete-process proc))
      (dolist (file (cons script temp-files)) (ignore-errors (delete-file file))))))

(provide 'test-elfeed-summary)
;;; test-elfeed-summary.el ends here
