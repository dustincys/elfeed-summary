;;; elfeed-summary-update-entry.el --- Metadata updaters for Elfeed entries  -*- lexical-binding: t; -*-

;; Author: Yanshuo Chu <yanshuochu@qq.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "30.2") (elfeed "3.5"))
;; Keywords: news
;; URL: https://github.com/dustincys/elfeed-summary

;;; Commentary:
;;
;; This module provides metadata extraction and update functions for
;; various academic publishers (Nature, Science, bioRxiv, PubMed).
;; Each function fetches article metadata from the publisher's page
;; or API and stores it in the Elfeed entry's meta fields.
;;
;; Usage:
;;   (require 'elfeed-summary-update-entry)
;;
;;; Code:

(require 'elfeed)
(require 'elfeed-summary-utils)
(require 'elfeed-summary-pubmed)

(declare-function elfeed-score-scoring-get-score-from-entry "elfeed-score" (entry))


;; ── Shared helpers ──────────────────────────────────────────────────────

(defun elfeed-summary--write-entry-metadata (entry data)
  "Write metadata alist DATA into ENTRY and save the database.
DATA is an alist with keys :title, :abstract, :doi, :authors,
:institution, and optionally :pmid."
  (let ((title (alist-get 'title data))
        (abstract (alist-get 'abstract data))
        (doi (alist-get 'doi data))
        (authors (alist-get 'authors data))
        (institution (alist-get 'institution data))
        (pmid (alist-get 'pmid data)))
    (when title (elfeed-meta--put entry :title title))
    (when abstract (elfeed-meta--put entry :abstract abstract))
    (when doi (elfeed-meta--put entry :doi doi))
    (when authors (elfeed-meta--put entry :authors authors))
    (when institution (elfeed-meta--put entry :author_corresponding_institution institution))
    (when pmid (elfeed-meta--put entry :pmid pmid))
    (elfeed-db-save)
    (elfeed-summary--refresh-elfeed-ui)))

(defun elfeed-summary--parse-biorxiv-json (entry json)
  "Parse bioRxiv API JSON response and write metadata to ENTRY."
  (let* ((collection (alist-get 'collection json))
         (paper (cond ((listp collection) (car (last collection)))
                      ((and collection (listp (car collection))) collection)
                      (t nil))))
    (when paper
      (let ((authors-raw (alist-get 'authors paper))
            (abstract (alist-get 'abstract paper))
            (api-doi (alist-get 'doi paper))
            (author_corresponding (alist-get 'author_corresponding paper))
            (institution (alist-get 'author_corresponding_institution paper)))
        (when api-doi (elfeed-meta--put entry :doi api-doi))
        (when abstract (elfeed-meta--put entry :abstract abstract))
        (when authors-raw
          (let ((authors (mapcar (lambda (x) (list :name (string-trim x)))
                                 (split-string authors-raw ";"))))
            (when author_corresponding
              (setf (elfeed-meta entry :author_corresponding) author_corresponding))
            (elfeed-meta--put entry :authors authors)))
        (when institution (elfeed-meta--put entry :author_corresponding_institution institution))
        (elfeed-db-save)
        (elfeed-summary--refresh-elfeed-ui)
        (message "Updated bioRxiv metadata: %s" api-doi)))))


;; ── Nature ─────────────────────────────────────────────────────────────

(defun elfeed-summary--update-nature-entry (&optional entry)
  "Update Nature paper metadata for ENTRY.
Extract JSON-LD metadata from Nature article page:
- title, abstract, authors, DOI, institution.
If ENTRY is nil, use current Elfeed entry."
  (interactive)
  (let* ((entry (or entry (elfeed-summary--get-current-entry)))
         (link (elfeed-entry-link entry)))
    (unless link
      (error "No entry link found"))
    (condition-case err
        (let ((buffer (url-retrieve-synchronously link t t 15)))
          (unless buffer
            (error "Failed retrieving Nature page"))
          (unwind-protect
              (with-current-buffer buffer
                (goto-char (point-min))
                (unless (re-search-forward "\r?\n\r?\n" nil t)
                  (error "Cannot find HTTP header end"))
                (let* ((dom (libxml-parse-html-region (point) (point-max)))
                       (script-nodes (dom-by-tag dom 'script))
                       (json-text nil))
                  (dolist (node script-nodes)
                    (when (string= (dom-attr node 'type) "application/ld+json")
                      (setq json-text (car (dom-children node)))))
                  (unless json-text
                    (error "No JSON-LD found"))
                  (let* ((json-object-type 'alist)
                         (json-array-type 'list)
                         (json-key-type 'symbol)
                         (data (json-read-from-string json-text))
                         (paper (alist-get 'mainEntity data))
                         (doi (when-let ((doi-url (alist-get 'sameAs paper)))
                                (replace-regexp-in-string "^https://doi.org/" "" doi-url)))
                         (authors-raw (alist-get 'author paper))
                         (authors (mapcar (lambda (a) (list :name (alist-get 'name a)))
                                          authors-raw))
                         (last-author (car (last authors-raw)))
                         (affiliations (alist-get 'affiliation last-author))
                         (first-affiliation (cond ((listp affiliations) (car affiliations))
                                                  ((vectorp affiliations) (aref affiliations 0))
                                                  (t nil)))
                         (metadata `((title . ,(alist-get 'headline paper))
                                     (abstract . ,(alist-get 'description paper))
                                     (doi . ,doi)
                                     (institution . ,(when first-affiliation
                                                      (alist-get 'name first-affiliation)))
                                     (authors . ,authors))))
                    (elfeed-summary--write-entry-metadata entry metadata)
                    (message "Updated Nature metadata: %s" doi)
                    metadata)))
            (kill-buffer buffer)))
      (error
       (message "Nature metadata update failed: %s (%S)" link err)
       nil))))


;; ── PubMed ─────────────────────────────────────────────────────────────

(defun elfeed-summary--update-pubmed-entry (&optional entry)
  "Update PubMed metadata for ENTRY."
  (interactive)
  (let* ((entry (or entry (elfeed-summary--get-current-entry)))
         (link (elfeed-entry-link entry)))
    (unless link
      (error "No entry link found"))
    (unless (string-match "pubmed\\.ncbi\\.nlm\\.nih\\.gov" link)
      (error "Not a PubMed URL"))
    (let ((pmid (elfeed-summary--pubmed-url-to-pmid link)))
      (unless pmid
        (error "Cannot extract PMID from PubMed URL"))
      (message "PubMed PMID: %s" pmid)
      (condition-case err
          (let* ((data (elfeed-summary--pubmed-fetch-by-pmid pmid))
                 (authors-full (alist-get 'authors data))
                 (last-author (car (last authors-full)))
                 (metadata `((title . ,(alist-get 'title data))
                             (abstract . ,(alist-get 'abstract data))
                             (doi . ,(alist-get 'doi data))
                             (pmid . ,pmid)
                             (institution . ,(car (alist-get 'affiliations last-author)))
                             (authors . ,(mapcar (lambda (a) (list :name (alist-get 'name a)))
                                                 authors-full)))))
            (elfeed-summary--write-entry-metadata entry metadata)
            (message "Updated PubMed metadata: PMID=%s DOI=%s"
                     pmid (alist-get 'doi data))
            metadata)
        (error
         (message "PubMed metadata update failed: %s (%S)" link err)
         nil)))))


;; ── Science ────────────────────────────────────────────────────────────

(defun elfeed-summary--update-science-entry (&optional entry)
  "Update Science paper metadata for ENTRY using PubMed."
  (interactive)
  (let* ((entry (or entry (elfeed-summary--get-current-entry)))
         (link (elfeed-entry-link entry)))
    (unless link
      (error "No entry link found"))
    (let ((doi (elfeed-summary--science-url-to-doi link)))
      (unless doi
        (error "Cannot extract DOI from Science URL"))
      (message "Science DOI: %s" doi)
      (condition-case err
          (let* ((data (elfeed-summary--pubmed-fetch-by-doi doi))
                 (authors-full (alist-get 'authors data))
                 (last-author (car (last authors-full)))
                 (metadata `((title . ,(alist-get 'title data))
                             (abstract . ,(alist-get 'abstract data))
                             (doi . ,doi)
                             (institution . ,(car (alist-get 'affiliations last-author)))
                             (authors . ,(mapcar (lambda (a) (list :name (alist-get 'name a)))
                                                 authors-full)))))
            (elfeed-summary--write-entry-metadata entry metadata)
            (message "Updated Science metadata: %s" doi)
            metadata)
        (error
         (message "Science metadata update failed: %s (%S)" link err)
         nil)))))


;; ── bioRxiv ────────────────────────────────────────────────────────────

(defun elfeed-summary--biorxiv-high-score-p (entry)
  "Return non-nil if ENTRY is a high-score bioRxiv entry.
Mirrors the former `my-feed' layer: the entry must carry the
`bioRxiv' tag and, when `elfeed-score' is installed, score > 200.
Without `elfeed-score' every bioRxiv entry qualifies (conservative)."
  (and (memq 'bioRxiv (elfeed-entry-tags entry))
       (or (not (fboundp 'elfeed-score-scoring-get-score-from-entry))
           (let ((score (elfeed-score-scoring-get-score-from-entry entry)))
             (and score (> score 200))))))

(defun elfeed-summary--update-biorxiv-entry (&optional entry)
  "Synchronously update bioRxiv metadata for ENTRY."
  (interactive)
  (let* ((entry (or entry (elfeed-summary--get-current-entry)))
         (doi (or (elfeed-meta entry :doi)
                  (elfeed-summary--extract-biorxiv-doi (elfeed-entry-link entry)))))
    (unless doi
      (error "No DOI found for bioRxiv entry"))
    (let ((url-request-extra-headers '(("User-Agent" . "Emacs"))))
      (condition-case err
          (elfeed-summary--parse-biorxiv-json
           entry
           (elfeed-summary--http-get-json
            (format "https://api.biorxiv.org/details/biorxiv/%s" doi)))
        (error (message "bioRxiv update failed: %S" err))))))

(defun elfeed-summary--update-biorxiv-entry-async (entry)
  "Retrieve bioRxiv metadata and update the canonical DB entry."
  (let ((doi (or (elfeed-meta entry :doi)
                 (elfeed-summary--extract-biorxiv-doi (elfeed-entry-link entry))))
        (id (elfeed-entry-id entry)))
    (when doi
      (url-retrieve
       (format "https://api.biorxiv.org/details/biorxiv/%s" doi)
       (lambda (status)
         (let ((response (current-buffer)))
           (unwind-protect
               (condition-case err
                   (progn
                     (when (plist-get status :error) (error "HTTP request failed"))
                     (elfeed-summary--skip-http-headers)
                     (when-let ((target (elfeed-db-get-entry id)))
                       (elfeed-summary--parse-biorxiv-json
                        target (json-parse-buffer :object-type 'alist :array-type 'list
                                                  :null-object nil :false-object nil))))
                 (error (message "bioRxiv async update failed: %S" err)))
             (when (buffer-live-p response) (kill-buffer response)))))
       nil t))))


;; ── Auto-update hook ───────────────────────────────────────────────────

(defun elfeed-summary--elfeed-auto-update-biorxiv (entry)
  "Schedule metadata enrichment for a newly inserted bioRxiv ENTRY."
  (when (and (elfeed-summary--biorxiv-high-score-p entry)
             (string-match-p "biorxiv\\.org" (or (elfeed-entry-link entry) "")))
    (let ((id (elfeed-entry-id entry)))
      (run-at-time 2 nil
                   (lambda ()
                     (when-let ((target (elfeed-db-get-entry id)))
                       (elfeed-summary--update-biorxiv-entry-async target)))))))

;; Automatically enrich high-score bioRxiv entries as they arrive
(remove-hook 'elfeed-new-entry-parse-hook #'elfeed-summary--elfeed-auto-update-biorxiv)
(add-hook 'elfeed-new-entry-hook #'elfeed-summary--elfeed-auto-update-biorxiv)


;; ── RSS/RDF namespace supplementation ───────────────────────────────────
;; Faithful, working port of the former `my-feed' layer's
;; `my-feed/elfeed-parse-rdf-namespaces'.  Elfeed parses feed XML with
;; namespace prefixes stripped, so the bundled `xml-query' patterns use
;; bare tag names (creator/doi/date/encoded/identifier).

(defun elfeed-summary--elfeed-supplement-rss-metadata (type entry-xml db-entry)
  "Supplement RSS/RDF ENTRY-XML metadata into DB-ENTRY.
Works on Nature, Science and other RSS 1.0/2.0 feeds: adds Dublin
Core creators, prism DOI, dc:date and content:encoded when elfeed's
own parser left those fields empty."
  (when (and (memq type '(:rss :rss1.0))
             (consp entry-xml))
    (condition-case nil
        (let* ((creators (xml-query-all* (creator *) entry-xml))
               (doi (or (car (xml-query-all* (doi *) entry-xml))
                        (when-let* ((ids (xml-query-all* (identifier *) entry-xml))
                                    (id (car ids)))
                          (and (string-prefix-p "doi:" id)
                               (substring id 4)))))
               (dc-date (car (xml-query-all* (date *) entry-xml)))
               (encoded (apply #'concat (xml-query-all* (encoded *) entry-xml))))
          ;; Authors (Dublin Core creators)
          (when (and creators (not (elfeed-meta db-entry :authors)))
            (setf (elfeed-entry-meta db-entry)
                  (append (elfeed-entry-meta db-entry)
                          (list :authors (mapcar (lambda (name) (list :name name)) creators)))))
          ;; DOI (prism:doi or dc:identifier with a doi: prefix)
          (when (and doi (not (elfeed-meta db-entry :doi)))
            (setf (elfeed-entry-meta db-entry)
                  (append (elfeed-entry-meta db-entry)
                          (list :doi doi))))
          ;; Date (dc:date, ISO 8601)
          (when (and dc-date (not (elfeed-entry-date db-entry)))
            (let ((time (elfeed-summary--parse-rdf-date dc-date)))
              (when time
                (setf (elfeed-entry-date db-entry)
                      (float-time time)))))
          ;; Full content (content:encoded)
          (when (and encoded (not (string-empty-p encoded))
                     (not (elfeed-entry-content db-entry)))
            (setf (elfeed-entry-content db-entry) encoded)))
      (error nil))))

(add-hook 'elfeed-new-entry-parse-hook
          #'elfeed-summary--elfeed-supplement-rss-metadata)


;; ── Unified dispatcher ─────────────────────────────────────────────────

(defun elfeed-summary--update-entry-info (&optional entry)
  "Dynamically update metadata for ENTRY based on source URL."
  (interactive)
  (let* ((entry (or entry (elfeed-summary--get-current-entry)))
         (link (elfeed-entry-link entry)))
    (unless link
      (error "No entry link found"))
    (cond
     ;; bioRxiv
     ((string-match-p "biorxiv\\.org" link)
      (message "Detected bioRxiv paper")
      (elfeed-summary--update-biorxiv-entry entry))
     ;; Nature
     ((string-match-p "nature\\.com" link)
      (message "Detected Nature paper")
      (elfeed-summary--update-nature-entry entry))
     ;; Science
     ((string-match-p "science\\.org" link)
      (message "Detected Science paper")
      (elfeed-summary--update-science-entry entry))
     ;; PubMed
     ((string-match-p "pubmed\\.ncbi\\.nlm\\.nih\\.gov\\|pubmed\\.gov" link)
      (message "Detected PubMed paper")
      (elfeed-summary--update-pubmed-entry entry))
     ;; unsupported
     (t (message "No metadata updater available for: %s" link)))))

(defun elfeed-summary--update-all-biorxiv-entries ()
  "Batch update all bioRxiv entries in Elfeed DB."
  (interactive)
  (let ((updated 0))
    (maphash
     (lambda (_id entry)
       (when (and (elfeed-summary--biorxiv-high-score-p entry)
                  (string-match-p "biorxiv\\.org" (or (elfeed-entry-link entry) "")))
         (setq updated (1+ updated))
         (message "Updating bioRxiv entry %d..." updated)
         (elfeed-summary--update-biorxiv-entry entry)))
     elfeed-db-entries)
    (elfeed-db-save)
    (elfeed-summary--refresh-elfeed-ui)
    (message "Processed %d bioRxiv entries (updated)" updated)))


(provide 'elfeed-summary-update-entry)
;;; elfeed-summary-update-entry.el ends here
