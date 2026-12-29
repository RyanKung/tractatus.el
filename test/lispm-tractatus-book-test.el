;;; lispm-tractatus-book-test.el --- Verify the shared edition  -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; These tests read the checked-in source data directly in an Emacs process
;; that needs neither a browser nor a generated copy of the book.

;;; Code:

(require 'ert)
(require 'lispm-tractatus-book)

(defun lispm-tractatus-book-test--page (id)
  "Return the page with printed number ID in the shared edition."
  (aref (lispm-tractatus-pages) (lispm-tractatus-index id)))

(ert-deftest lispm-tractatus-book-joins-all-five-texts-in-order ()
  "Every proposition has a score, title, translation and valid references."
  (let ((pages (lispm-tractatus-pages))
        (topics (make-hash-table :test #'equal)))
    (should (length= pages 526))
    (should (equal (lispm-tractatus-page-id (aref pages 0)) "1"))
    (should (equal (lispm-tractatus-page-id (aref pages 525)) "7"))
    (cl-loop for page across pages for position from 0
             for id = (lispm-tractatus-page-id page)
             do
             (should (= (lispm-tractatus-index id) position))
             (when (> position 0)
               (should (string< (lispm-tractatus-page-id
                                 (aref pages (1- position))) id)))
             (should (memq (lispm-tractatus-page-scene page)
                           '(world local picture language recursion logic limit)))
             (should (consp (lispm-tractatus-page-terms page)))
             (should (seq-every-p #'symbolp (lispm-tractatus-page-terms page)))
             (puthash (lispm-tractatus-page-topic page) t topics)
             (should (seq-every-p #'lispm-tractatus-index
                                  (lispm-tractatus-references page)))
             (dolist (lang '(zh ja en de es))
               (should-not (string-blank-p (lispm-tractatus-text page lang)))
               (should-not (string-blank-p (lispm-tractatus-title page lang)))))
    (should (= (hash-table-count topics) 116))))

(ert-deftest lispm-tractatus-book-preserves-textual-identifiers ()
  "Do not treat identifiers as decimals or conflate local and topic scores."
  (should (= (lispm-tractatus-index "2.01") 8))
  (should-not (lispm-tractatus-index "2.010"))
  (should-not (lispm-tractatus-index 2.01))
  (let ((page (lispm-tractatus-book-test--page "2.1514")))
    (should (equal (lispm-tractatus-page-topic page) "2.15"))
    (should (eq (lispm-tractatus-page-scene page) 'recursion))
    (should (equal (lispm-tractatus-page-terms page) '(pair projection)))
    (should (equal (lispm-tractatus-references page)
                   '("2.151" "2.1514" "2.1515" "3.21")))))

(ert-deftest lispm-tractatus-book-translates-captions-and-original ()
  "Titles, control labels and the original use the same edition order."
  (let* ((page (lispm-tractatus-book-test--page "4.001"))
         (rows (lispm-tractatus--read-rows "messages.tsv"))
         (title (assoc (lispm-tractatus-page-caption page) rows)))
    (should (equal (mapcar (apply-partially #'lispm-tractatus-title page)
                           '(zh ja en de es))
                   (cdr title)))
    (should (equal (lispm-tractatus-title page 'en) "Language")))
  (should (equal (lispm-tractatus-label "matrix" 'es) "Matriz"))
  (should (equal (lispm-tractatus-label "unknown-key" 'ja) "unknown-key"))
  (should (equal (lispm-tractatus-text
                  (lispm-tractatus-book-test--page "1.1") 'de)
                 "Die Welt ist die Gesamtheit der Tatsachen, nicht der Dinge.")))

(ert-deftest lispm-tractatus-book-rejects-invalid-message-tables ()
  "Reject ambiguous keys, missing translations and legacy headers."
  (pcase-let* ((`(,header ,row . ,_) (lispm-tractatus--read-rows "messages.tsv"))
               (blank (append (butlast row) '(""))))
    (dolist (table (list (list (cdr header) (cdr row))
                         (list header row row)
                         (list header (cons "two words" (cdr row)))
                         (list header (cons "MixedCase" (cdr row)))
                         (list header (cons "0bad" (cdr row)))
                         (list header (cdr row))
                         (list header blank)))
      (cl-letf (((symbol-function 'lispm-tractatus--read-rows)
                 (lambda (_file) table)))
        (should-error (lispm-tractatus--load-labels)
                      :type 'lispm-tractatus-book-error)))))

(ert-deftest lispm-tractatus-book-german-formulas-and-diagrams ()
  "Retain grouped bounds, truth-table lines and captions without HTML."
  (cl-flet ((german (id)
              (lispm-tractatus-text (lispm-tractatus-book-test--page id) 'de)))
    (should (string-search "K_{n}=∑_{ν=0}^{n}(n über ν)" (german "4.27")))
    (should (string-match-p "p +q +r\nW +W +W" (german "4.31")))
    (should (string-search "[Auge und Gesichtsfeld]" (german "5.6331")))
    (should-not (string-search "<svg" (german "6.1203")))
    (should (string-search "Ω^{4′}" (german "6.241")))))

(ert-deftest lispm-tractatus-book-locale-follows-ordered-preferences ()
  "Ignore unsupported preferences and normalize region and script tags."
  (let ((process-environment '("LANGUAGE=fr:es_MX.UTF-8:ja"
                               "LC_ALL=zh-Hant-HK"
                               "LC_MESSAGES=DE_de.UTF-8"
                               "LANG=ja_JP")))
    (should (eq (lispm-tractatus-locale) 'es))
    (setenv "LANGUAGE" "")
    (should (eq (lispm-tractatus-locale) 'zh))
    (setenv "LC_ALL" nil)
    (should (eq (lispm-tractatus-locale) 'de))
    (setenv "LC_MESSAGES" nil)
    (should (eq (lispm-tractatus-locale) 'ja))
    (setenv "LANG" "C.UTF-8")
    (should (eq (lispm-tractatus-locale) 'en))))

(ert-deftest lispm-tractatus-book-rejects-incomplete-translation ()
  "Report the missing language and identifier before caching a partial book."
  (let ((editions (list (cons 'ja (make-hash-table :test #'equal)))))
    (should-error (lispm-tractatus--bodies "2.01" editions)
                  :type 'lispm-tractatus-book-error)))

(provide 'lispm-tractatus-book-test)
;;; lispm-tractatus-book-test.el ends here
