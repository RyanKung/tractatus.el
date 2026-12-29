;;; smoke.el --- Exercise the unpacked reader in a disposable profile -*- lexical-binding: t; no-byte-compile: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; This is a source-only command-line script.  Package installers that
;; recurse into packaging/ should compile only the actual libraries.

;; Load after startup, never inside an interactive user session.  The test
;; edits a temporary copy of the reading, then exits with the test status.

;;; Code:

(require 'cl-lib)

(condition-case problem
    (let ((lispm-tractatus-state-file nil))
      ;; Loading a second Lisp file restores the previous current buffer.
      (set-buffer (window-buffer (selected-window)))
      (cl-assert (derived-mode-p 'lispm-tractatus-mode))
      (cl-assert (file-in-directory-p (symbol-file 'lispm-ui-tty-p)
                                      lispm-kit-app-bundle-directory))
      (cl-assert (= 526 (length (lispm-tractatus-pages))))
      (cl-assert (eq 'en (lispm-tractatus--language)))
      (lispm-tractatus-goto "4.001")
      (lispm-tractatus-select 31)
      (lispm-tractatus-zoom "ABAAAA")
      (lispm-tractatus-toggle)
      (lispm-tractatus-pair)
      (lispm-tractatus-view 'matrix)
      (when (display-graphic-p)
        (cl-assert lispm-tractatus--drawing-now))
      (dolist (language '(zh ja es de en))
        (lispm-tractatus-language language)
        (cl-assert (eq language (lispm-tractatus--language))))
      (cl-assert (eq 'matrix (lispm-tractatus-r-view lispm-tractatus--reading)))
      (cl-assert (lispm-tractatus-r-paired lispm-tractatus--reading))
      (cl-assert (equal "ABAAAA" (lispm-tractatus--path)))
      (cl-assert (not (lispm-tractatus--on-p lispm-tractatus--reading "ABAAAA" 31)))
      (cl-assert (lispm-tractatus--on-p lispm-tractatus--reading "BBAAAA" 31))
      (lispm-tractatus-goto "7")
      (cl-assert (equal "7" (lispm-tractatus-page-id (lispm-tractatus--page))))
      (message "Passed on %s, Emacs %s. 526 pages, five editions, paired matrix."
               system-type emacs-version)
      (kill-emacs 0))
  (error (message "Tractatus smoke test failed on %s: %S" system-type problem)
         (kill-emacs 1)))

;;; smoke.el ends here
