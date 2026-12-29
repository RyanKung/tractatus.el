;;; start.el --- Isolated startup for portable releases -*- lexical-binding: t; no-byte-compile: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; This is a source-only command-line script.  Package installers that
;; recurse into packaging/ should compile only the actual libraries.

;; Loaded only by a dedicated launcher.  The Store calls the regular
;; reader command inside the user's Emacs and never runs this file.

;;; Code:

(when (version< emacs-version "30.1")
  (error "Tractatus requires Emacs 30.1 or later"))

;; Resolve read-only resources from this file, even for a relocated
;; installation.  Keep preferences and generated files outside it.
(let* ((root (file-name-directory load-file-name))
       (base (if (eq system-type 'windows-nt)
                 (or (getenv "LOCALAPPDATA") (getenv "APPDATA") "~")
               (or (getenv "XDG_STATE_HOME") "~/.local/state")))
       (state (file-name-as-directory
               (expand-file-name (or (getenv "LISPM_APP_STATE_DIR")
                                     (expand-file-name "tractatus" base))))))
  (make-directory state t)
  (setq user-emacs-directory state
        default-directory state
        custom-file (expand-file-name "custom.el" state)
        native-comp-jit-compilation nil
        frame-title-format "Tractatus"
        inhibit-startup-screen t)
  (add-to-list 'load-path (expand-file-name "lispm-ui" root))
  (add-to-list 'load-path root)
  (require 'lispm-tractatus-standalone)
  (setq lispm-kit-app-bundle-directory root
        lispm-kit-app-resources-directory root
        lispm-kit-app-state-directory state)
  (when (display-graphic-p)
    (menu-bar-mode -1)
    (tool-bar-mode -1)
    (scroll-bar-mode -1))
  (lispm-tractatus-standalone))

;;; start.el ends here
