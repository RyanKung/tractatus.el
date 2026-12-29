;;; lispm-tractatus-standalone.el --- Standalone reader window -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; Entry point for lispm-package.  The ordinary reader and the Store
;; command never change the hosting Emacs frame or its quit behavior.

;;; Code:

(require 'lispm-kit-app)
(require 'lispm-tractatus)

(defun lispm-tractatus-standalone ()
  "Open the packaged book with its own frame, local assets and saved place."
  (interactive)
  (unless (lispm-kit-app-standalone-p)
    (user-error "Use M-x lispm-tractatus outside the application bundle"))
  (setq lispm-tractatus-source-directory (lispm-kit-app-resource-file "src/")
        lispm-tractatus-state-file (lispm-kit-app-state-file "lispm-tractatus.eld"))
  (when (display-graphic-p)
    (set-background-color "#f6f4ed")
    (set-fringe-mode 0)
    (set-frame-size nil (min 1230 (floor (* 0.86 (display-pixel-width))))
                    (min 820 (floor (* 0.82 (display-pixel-height)))) t))
  (lispm-tractatus)
  (local-set-key (kbd "q") #'save-buffers-kill-emacs))

(provide 'lispm-tractatus-standalone)
;;; lispm-tractatus-standalone.el ends here
