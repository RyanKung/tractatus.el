;;; lispm-tractatus-integration-test.el --- Test the standalone reader -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1") (lispm-ui "0.14.5"))

;;; Commentary:

;; Run in clean batch Emacs with the reader and lispm-ui on the load path.
;; Exercise the real reader commands and text buttons, using a private
;; state file for each test.  Never replace a pre-existing reader buffer.

;;; Code:

(require 'ert)
(require 'ert-x)
(require 'lispm-tractatus)

(defun lispm-tractatus-integration--session (test)
  "Call TEST in a new reader with isolated storage and window state."
  (when (get-buffer "*Tractatus*") (ert-skip "Reader already open"))
  (ert-with-temp-directory directory
    (let ((lispm-tractatus-state-file (expand-file-name "book/state.eld" directory))
          (process-environment (copy-sequence process-environment)))
      (setenv "LANGUAGE" "ja_JP:zh_CN")
      (cl-letf (((symbol-function 'lispm-kit-system-language) (lambda () 'ja)))
        (save-window-excursion
          (unwind-protect
              (progn
                (lispm-tractatus)
                (funcall test))
            (when-let* ((reader (get-buffer "*Tractatus*")))
              (kill-buffer reader))))))))

(defun lispm-tractatus-integration--reopen ()
  "Kill the test reader and reopen it from its state file."
  (should (derived-mode-p 'lispm-tractatus-mode))
  (should (kill-buffer (current-buffer)))
  (lispm-tractatus)
  (should-not lispm-tractatus--history))

(defun lispm-tractatus-integration--keys (&rest keys)
  "Invoke the mode commands bound to KEYS in their actual keymap."
  (dolist (key keys)
    (let ((command (key-binding (kbd key))))
      (should (commandp command))
      (call-interactively command))))

(defun lispm-tractatus-integration--button (label)
  "Activate the first button whose visible text equals LABEL."
  (let ((found (cl-loop for button = (next-button (point-min))
                        then (next-button (button-start button))
                        while button
                        when (equal (button-label button) label) return button)))
    (should found)
    (button-activate found)))

(defun lispm-tractatus-integration--counts ()
  "Read both outer judgments from the current fact tree."
  (let ((facts (lispm-tractatus-r-facts lispm-tractatus--reading)))
    (mapcar (lambda (letter) (lispm-tractatus-differences facts "" letter))
            '(A B))))

(ert-deftest lispm-tractatus-integration-standalone-default-and-system ()
  "Start in English on a Japanese host and honor a deliberate system choice."
  (lispm-tractatus-integration--session
   (lambda ()
     (should (derived-mode-p 'lispm-tractatus-mode))
     (should (derived-mode-p 'lispm-ui-view-mode))
     (should-not (featurep 'lispm-desktop))
     (should buffer-read-only)
     (should (eq 'en (lispm-tractatus--language)))
     (should (string-search "The world is everything that is the case."
                            (buffer-string)))
     (lispm-tractatus-language 'auto)
     (should (eq 'ja (lispm-tractatus--language)))
     (lispm-tractatus-integration--reopen)
     (should (eq 'ja (lispm-tractatus--language)))
     (let ((lispm-ui-choose-function
            (lambda (items &rest _)
              (should (equal (alist-get 'auto items)
                             (lispm-tractatus-label "system-language" 'ja)))
              (dolist (lang '(zh ja en de es))
                (should (equal (alist-get lang items)
                               (lispm-tractatus-label "language-name" lang))))
              (should (equal (alist-get 'es items) "Español"))
              '(es))))
       (lispm-tractatus-integration--keys "l"))
     (lispm-tractatus-integration--reopen)
     (should (eq 'es (lispm-tractatus--language)))
     (should (string-search (lispm-tractatus-text (lispm-tractatus--page) 'es)
                            (buffer-string))))))

(ert-deftest lispm-tractatus-integration-order-and-typed-jump ()
  "Follow book order, type a decimal ID, and stop at both endpoints."
  (lispm-tractatus-integration--session
   (lambda ()
     (lispm-tractatus-integration--keys "<left>" "p")
     (should-not lispm-tractatus--history)
     (should (equal (lispm-tractatus-page-id (lispm-tractatus--page)) "1"))
     (lispm-tractatus-integration--keys "<right>" "n")
     (should (equal (lispm-tractatus-page-id (lispm-tractatus--page)) "1.11"))
     (let ((completing-read-function
            (lambda (_prompt items &rest _)
              (should (= (length items) 526))
              " 4.001 ")))
       (lispm-tractatus-integration--keys "i"))
     (should (equal (lispm-tractatus-page-id (lispm-tractatus--page)) "4.001"))
     (should-error (lispm-tractatus-goto "4.0001") :type 'user-error)
     (lispm-tractatus-goto "7")
     (let ((history lispm-tractatus--history))
       (lispm-tractatus-integration--keys "n" "<right>")
       (should (eq history lispm-tractatus--history)))
     (should (= (lispm-tractatus-r-index lispm-tractatus--reading) 525))
     (lispm-tractatus-integration--keys "u")
     (should (equal (lispm-tractatus-page-id (lispm-tractatus--page)) "4.001")))))

(ert-deftest lispm-tractatus-integration-fifth-layer-alias-and-scopes ()
  "Keep a fifth-level cut across zoom, views, scope changes, and undo."
  (lispm-tractatus-integration--session
   (lambda ()
     (lispm-tractatus-goto "4.001")
     (lispm-tractatus-integration--keys "a" "A" "a" "a" "a" "x")
     (should (equal (lispm-tractatus-integration--counts) '(2 1)))
     (should (string-search "A  False (2)" (buffer-string)))
     (lispm-tractatus-integration--keys "<backspace>" "m")
     (should (equal (lispm-tractatus--path) "AAAA"))
     (should (= (lispm-tractatus-selected lispm-tractatus--reading) 84))
     (should (equal (lispm-tractatus-selection lispm-tractatus--reading)
                    '("AAAAA" . 31)))
     (should-not (lispm-tractatus--on-p lispm-tractatus--reading "AAAA" 84))
     (lispm-tractatus-integration--keys "x")
     (should (equal (lispm-tractatus-integration--counts) '(0 0)))
     (lispm-tractatus-integration--keys "u")
     (lispm-tractatus-integration--button "Cut chain")
     (should (equal (lispm-tractatus-integration--counts) '(0 infinite)))
     (lispm-tractatus-integration--button "Cut everywhere")
     (should (equal (lispm-tractatus-integration--counts) '(0 0)))
     (lispm-tractatus-language 'zh)
     (lispm-tractatus-integration--keys "d" "u")
     (should (equal (lispm-tractatus-integration--counts) '(0 infinite)))
     (lispm-tractatus-integration--keys "u")
     (should (equal (lispm-tractatus-integration--counts) '(2 1)))
     (should (eq (lispm-tractatus--language) 'zh))
     (should (eq (lispm-tractatus-r-view lispm-tractatus--reading) 'matrix))
     (should-not (lispm-tractatus-r-german lispm-tractatus--reading)))))

(ert-deftest lispm-tractatus-integration-pair-round-trip ()
  "Keep both magnified paths and their distinct facts across a restart."
  (lispm-tractatus-integration--session
   (lambda ()
     (lispm-tractatus-select 12)
     (lispm-tractatus-goto "4.001")
     (lispm-tractatus-select 31)
     (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "abaaaa")))
       (lispm-tractatus-integration--keys "j"))
     (lispm-tractatus-integration--keys "x" "c" "m")
     (should (lispm-tractatus-r-paired lispm-tractatus--reading))
     (should (equal (lispm-tractatus--path) "ABAAAA"))
     (should (string-search "ABAAAA ↤ BBAAAA" (buffer-string)))
     (let* ((pos (text-property-any (point-min) (point-max) 'button-data 31))
            (other (text-property-any (1+ pos) (point-max) 'button-data 31)))
       (should (equal "□" (button-label (button-at pos))))
       (should (equal "■" (button-label (button-at other))))
       (button-activate (button-at other)))
     (should (equal (lispm-tractatus--path) "BBAAAA"))
     (lispm-tractatus-integration--keys "m" "n" "p")
     (should (lispm-tractatus-r-paired lispm-tractatus--reading))
     (should (string-search "ABAAAA ↤ BBAAAA" (buffer-string)))
     (lispm-tractatus-select 141)
     (lispm-tractatus-integration--keys "x" "m" "d")
     (lispm-tractatus-language 'ja)
     (let ((saved lispm-tractatus--reading))
       (should (file-readable-p lispm-tractatus-state-file))
       (lispm-tractatus-integration--reopen)
       (should (equal saved lispm-tractatus--reading))
       (should (equal (lispm-tractatus-selection saved) '("BBAAAA" . 141)))
       (should (eq 'matrix (lispm-tractatus-r-view saved)))
       (should (eq 'ja (lispm-tractatus--language)))
       (should (= (lispm-tractatus-r-basis saved) 12))
       (should-not (lispm-tractatus--on-p saved "ABAAAA" 31))
       (should (lispm-tractatus--on-p saved "BBAAAA" 31))
       (should-not (lispm-tractatus--on-p saved "BBAAAA" 141))))))

(ert-deftest lispm-tractatus-integration-one-link-across-readings ()
  "Follow one ordinary fact through picture, atom, and tautology."
  (lispm-tractatus-integration--session
   (lambda ()
     (let ((lispm-tractatus-state-file nil))
       (lispm-tractatus-goto "1.21")
       (lispm-tractatus-integration--keys "x" "<right>" "<right>")
       (should (equal (lispm-tractatus-page-id (lispm-tractatus--page)) "2.01"))
       (should (string-match-p "b → c +Absent" (buffer-string)))
       (lispm-tractatus-goto "2.141")
       (should (string-match-p "j → k → l +↦ +p ∧ q +False" (buffer-string)))
       (lispm-tractatus-goto "4.25")
       (should (string-match-p "j → k +↦ +p +False" (buffer-string)))
       (lispm-tractatus-goto "4.46")
       (should (string-match-p "p ∨ ¬p +True" (buffer-string)))
       (should (string-match-p "p ∧ ¬p +False" (buffer-string)))
       (lispm-tractatus-goto "7")
       (should-not (text-property-any (point-min) (point-max) 'button-data 24))
       (should (text-property-any (point-min) (point-max) 'button-data 9)))
     (should-not (file-exists-p lispm-tractatus-state-file)))))

(ert-deftest lispm-tractatus-integration-bad-state-falls-back ()
  "A missing, truncated, or unsupported state starts a clean reading."
  (lispm-tractatus-integration--session
   (lambda ()
     (should (equal lispm-tractatus--reading (lispm-tractatus-new)))
     (lispm-tractatus-goto "7")
     (dolist (bad (list "" "(" "#s(lispm-tractatus-reading)" "(:old-format t)"
                        (prin1-to-string (lispm-tractatus-new :index 526))
                        (prin1-to-string (lispm-tractatus-new :path "abc"))
                        (prin1-to-string (lispm-tractatus-new :paired t))
                        (prin1-to-string (lispm-tractatus-new :facts '(("**" . 1))))))
       (with-temp-file lispm-tractatus-state-file (insert bad))
       (lispm-tractatus-integration--reopen)
       (should (equal lispm-tractatus--reading (lispm-tractatus-new)))))))

(ert-deftest lispm-tractatus-integration-match-menu ()
  "Apply a chain edit, cancel, and then edit the whole network."
  (lispm-tractatus-integration--session
   (lambda ()
     (lispm-tractatus-goto "4.001")
     (lispm-tractatus-zoom "AAAAA")
     (lispm-tractatus-toggle)
     (let* ((choice '(cut-chain))
            (lispm-ui-choose-function
             (lambda (items &rest _)
               (should (equal (alist-get 'cut-all items) "Cut everywhere"))
               choice)))
       (lispm-tractatus-integration--keys "s")
       (should (equal (lispm-tractatus-integration--counts) '(0 infinite)))
       (let ((history lispm-tractatus--history))
         (setq choice nil)
         (lispm-tractatus-integration--keys "s")
         (should (eq history lispm-tractatus--history)))
       (setq choice '(cut-all))
       (lispm-tractatus-integration--keys "s")
       (should (equal (lispm-tractatus-integration--counts) '(0 0)))
       (should-not (lispm-tractatus--on-p lispm-tractatus--reading "BBAAAA" 31))))))

(ert-deftest lispm-tractatus-integration-graphical-frame-without-svg ()
  "Use text cells and release old image controls on an SVG-less frame."
  (lispm-tractatus-integration--session
   (lambda ()
     (let* ((window (selected-window))
            (frame (window-frame window))
            (initial (copy-tree face-remapping-alist))
            (svg t))
       (cl-letf (((symbol-function 'display-graphic-p)
                  (lambda (&optional target) (eq (or target frame) frame)))
                 ((symbol-function 'lispm-ui-tty-p)
                  (lambda (&optional target) (and (eq target frame) (not svg))))
                 ((symbol-function 'window-body-width)
                  (lambda (_window &optional pixels) (if pixels 960 96)))
                 ((symbol-function 'window-body-height)
                  (lambda (_window &optional pixels) (if pixels 640 32))))
         (should (equal (lispm-tractatus--measure window) '(960 640 t)))
         (setq lispm-tractatus--inks '(:ink "#000000")
               lispm-tractatus--remaps
               (list (face-remap-add-relative 'default :weight 'bold))
               svg nil)
         (lispm-tractatus-render window)
         (should (equal lispm-tractatus--dimensions '(96 32 nil)))
         (should-not lispm-tractatus--drawing-now)
         (should-not lispm-tractatus--inks)
         (should (equal initial face-remapping-alist))
         (should (string-search "The world is everything that is the case."
                                (buffer-string))))))))

(ert-deftest lispm-tractatus-integration-reading-measures ()
  "Keep both the picture and text inside each supported window width."
  (dolist (width '(320 530 815 830 831 900 1230 1800))
    (dolist (height '(410 660 960))
      (pcase-let ((`(,wide ,margin ,size ,gap ,column)
                   (lispm-tractatus--layout width height)))
        (should (eq wide (>= width 831)))
        (should (<= (+ (* 2 margin) (if wide (+ size gap column) (max size column)))
                    width))
        (should (>= column 280))))))

(provide 'lispm-tractatus-integration-test)
;;; lispm-tractatus-integration-test.el ends here
