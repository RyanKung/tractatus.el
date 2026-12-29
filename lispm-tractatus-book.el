;;; lispm-tractatus-book.el --- Read the Tractatus edition  -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; The three score files give the order, scene and focus of each page.
;; Read each translation by its exact printed proposition number.  Topic
;; boundaries and cross-references come from the local subject index.
;; Loading is lazy.  All reader buffers share one read-only collection.

;;; Code:

(require 'cl-lib)
(require 'dom)
(require 'json)
(require 'seq)
(require 'subr-x)
(require 'xml)

(defvar lispm-tractatus-source-directory
  (expand-file-name "src/" (file-name-directory (or load-file-name buffer-file-name)))
  "Book data inside the checkout, or the standalone launcher's resource path.")

(defun lispm-tractatus-source (name)
  "Return the absolute path of NAME within the edition's source directory."
  (expand-file-name name lispm-tractatus-source-directory))

(defconst lispm-tractatus--editions
  '((zh . "chinese.json") (ja . "ja.json") (en . "en.json")
    (de . "german.json") (es . "es.json"))
  "Languages and book files in the column order of messages.tsv.")

(defun lispm-tractatus--primary-language (tag)
  "Return the supported language symbol for locale TAG, or nil."
  (let ((primary (downcase (car (split-string (string-trim tag) "[-_.@]")))))
    (car (assq (intern-soft primary) lispm-tractatus--editions))))

(defun lispm-tractatus-locale ()
  "Return the first supported language from the environment, else English.
Read LANGUAGE preferences from left to right, then LC_ALL, LC_MESSAGES
and LANG.  Region and script variants use the same edition."
  (or (seq-some (lambda (name)
                  (seq-some #'lispm-tractatus--primary-language
                            (split-string (or (getenv name) "") ":" t)))
                '("LANGUAGE" "LC_ALL" "LC_MESSAGES" "LANG"))
      'en))

(cl-defstruct (lispm-tractatus-page
               (:constructor lispm-tractatus--make-page)
               (:copier nil))
  "One proposition with a textual ID, a SCENE and its list of focus TERMS.
TOPIC is the first ID of its section, CAPTION the message key,
REFS the related IDs, and BODIES an alist of language symbols to text."
  (id nil :type string :read-only t)
  (scene nil :type symbol :read-only t)
  (terms nil :type list :read-only t)
  (topic nil :type string :read-only t)
  (caption nil :type string :read-only t)
  (refs nil :type list :read-only t)
  (bodies nil :type list :read-only t))

(cl-defstruct (lispm-tractatus--book (:constructor lispm-tractatus--make-book))
  "PAGES in reading order, an INDEX of their positions, and UI LABELS."
  (pages nil :type vector :read-only t)
  (index nil :type hash-table :read-only t)
  (labels nil :type hash-table :read-only t))

(defvar lispm-tractatus--edition nil
  "Shared book assembled on first access, or nil until fully loaded.")

(define-error 'lispm-tractatus-book-error "Inconsistent Tractatus edition")

(defun lispm-tractatus--read-rows (file)
  "Return the tab-separated fields in FILE, excluding comments and blanks."
  (with-temp-buffer
    (let ((coding-system-for-read 'utf-8))
      (insert-file-contents (lispm-tractatus-source file)))
    (cl-loop for line in (split-string (buffer-string) "\n" t)
             unless (string-prefix-p "#" line)
             collect (split-string line "\t"))))

(defun lispm-tractatus--load-labels ()
  "Index UI translations by unique message key and language."
  (pcase-let* ((`(,header . ,rows) (lispm-tractatus--read-rows "messages.tsv"))
               (case-fold-search nil)
               (languages (mapcar #'car lispm-tractatus--editions))
               (labels (make-hash-table :test #'equal)))
    (unless (equal header (cons "key" (mapcar #'symbol-name languages)))
      (signal 'lispm-tractatus-book-error (list "messages.tsv" header)))
    (pcase-dolist (`(,key . ,translations) rows)
      (unless (and (length= translations (length languages))
                   (not (gethash key labels))
                   (string-match-p "\\`[a-z][a-z0-9-]*\\'" key)
                   (not (seq-some #'string-blank-p translations)))
        (signal 'lispm-tractatus-book-error (list "messages.tsv" key)))
      (puthash key (cl-pairlis languages translations) labels))
    labels))

(defun lispm-tractatus--german-node (node)
  "Render one German XML NODE as text, preserving mathematical grouping.
Use accessible figure captions, separate table rows and spell out the
bounds of sums so the text also works on a terminal without images."
  (if (stringp node)
      node
    (let* ((parts (mapcar #'lispm-tractatus--german-node (dom-children node)))
           (text (string-join parts)))
      (pcase (dom-tag node)
        ('svg (format "[%s]\n" (dom-attr node 'aria-label)))
        ('br "\n")
        ((or 'p 'tr 'table) (concat (string-trim text) "\n"))
        ((or 'td 'th) (concat text "  "))
        ('span (if (equal (dom-attr node 'class) "bar") (concat text "̅") text))
        ('sup (format "^{%s}" text))
        ('sub (format "_{%s}" text))
        ('msub (apply #'format "%s_{%s}" parts))
        ('msubsup (apply #'format "%s_{%s}^{%s}" parts))
        ;; Both zero-thickness fractions in this edition denote binomials.
        ('mfrac (string-join parts " über "))
        (_ text)))))

(defun lispm-tractatus--german-text (fragment)
  "Decode the German HTML FRAGMENT using the built-in XML reader."
  (with-temp-buffer
    (insert "<body>" (string-replace "<br>" "<br/>" fragment) "</body>")
    (let ((body (lispm-tractatus--german-node (car (xml-parse-region)))))
      (string-trim (replace-regexp-in-string "\n +" "\n" body)))))

(defun lispm-tractatus--load-edition (entry)
  "Read the JSON table for a language and filename pair ENTRY."
  (pcase-let ((`(,lang . ,name) entry))
    (with-temp-buffer
      (let ((coding-system-for-read 'utf-8))
        (insert-file-contents (lispm-tractatus-source name)))
      (cons lang (json-parse-buffer :object-type 'hash-table)))))

(defun lispm-tractatus--bodies (id editions)
  "Return the texts for ID in all EDITIONS, reporting any missing entry."
  (cl-loop for (lang . table) in editions
           for text = (gethash id table)
           unless (and (stringp text) (not (string-blank-p text)))
           do (signal 'lispm-tractatus-book-error (list lang id))
           collect (cons lang (if (eq lang 'de)
                                  (lispm-tractatus--german-text text)
                                text))))

(defun lispm-tractatus--load-book ()
  "Join the score, subject index and five texts into one validated book."
  (let* ((editions (mapcar #'lispm-tractatus--load-edition
                           lispm-tractatus--editions))
         (labels (lispm-tractatus--load-labels))
         (topics (lispm-tractatus--read-rows "subjects.tsv"))
         (score (seq-mapcat #'lispm-tractatus--read-rows
                            '("score-123.tsv" "score-45.tsv" "score-67.tsv")))
         (pages (make-vector (length score) nil))
         (index (make-hash-table :test #'equal))
         topic caption refs)
    (unless (and (length= pages 526)
                 (seq-every-p (lambda (entry)
                                (= (hash-table-count (cdr entry)) (length pages)))
                              editions))
      (signal 'lispm-tractatus-book-error '(length)))
    (cl-loop for (id scene terms) in score
             for position from 0
             do
             (when-let* ((section (assoc id topics #'equal)))
               (pcase-let ((`(,anchor ,_mode ,title ,related) section))
                 (setq topic anchor caption title refs (split-string related))))
             (when (or (gethash id index) (null (gethash caption labels)))
               (signal 'lispm-tractatus-book-error (list id caption)))
             (puthash id position index)
             (aset pages position
                   (lispm-tractatus--make-page
                    :id id :scene (intern scene)
                    :terms (mapcar #'intern (split-string terms))
                    :topic topic :caption caption :refs refs
                    :bodies (lispm-tractatus--bodies id editions))))
    (lispm-tractatus--make-book :pages pages :index index :labels labels)))

(defun lispm-tractatus--book ()
  "Get the shared book, caching it only after all source files load."
  (or lispm-tractatus--edition
      (setq lispm-tractatus--edition (lispm-tractatus--load-book))))

(defun lispm-tractatus-pages ()
  "Return the shared vector of all propositions in reading order."
  (lispm-tractatus--book-pages (lispm-tractatus--book)))

(defun lispm-tractatus-index (id)
  "Return the zero-based position of printed ID, or nil if it is unknown."
  (gethash id (lispm-tractatus--book-index (lispm-tractatus--book))))

(defun lispm-tractatus-label (key lang)
  "Translate message KEY into LANG, keeping KEY for an unknown label."
  (let ((labels (lispm-tractatus--book-labels (lispm-tractatus--book))))
    (alist-get lang (gethash key labels) key)))

(defun lispm-tractatus-title (page lang)
  "Return the title of the topic containing PAGE in language LANG."
  (lispm-tractatus-label (lispm-tractatus-page-caption page) lang))

(defun lispm-tractatus-references (page)
  "Return the related proposition IDs assigned to the topic of PAGE."
  (lispm-tractatus-page-refs page))

(defun lispm-tractatus-text (page lang)
  "Return the text of PAGE in LANG, falling back to English."
  (let ((bodies (lispm-tractatus-page-bodies page)))
    (or (alist-get lang bodies) (alist-get 'en bodies))))

(provide 'lispm-tractatus-book)
;;; lispm-tractatus-book.el ends here
