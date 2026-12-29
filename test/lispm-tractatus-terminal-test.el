;;; lispm-tractatus-terminal-test.el --- Test text diagrams  -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; Walk each rendered layout as text buttons, independent of Emacs frames.

;;; Code:

(require 'ert)
(require 'lispm-tractatus-terminal)

(defun lispm-tractatus-terminal-test--render (view width &optional quiet)
  "Draw VIEW at WIDTH with one missing stroke, using page 7 when QUIET."
  (lispm-tractatus-terminal
   (aref (lispm-tractatus-pages) (lispm-tractatus-index (if quiet "7" "4.001")))
   'de "BA" 84 (lispm-tractatus-set nil "BAA" 31 nil) view width))

(defun lispm-tractatus-terminal-test--buttons (text)
  "Return a list of visible edge numbers in TEXT in keyboard order."
  (with-temp-buffer
    (insert text)
    (cl-loop for pos = (point-min) then (button-start button)
             for button = (next-button pos)
             while button collect (button-get button 'button-data))))

(ert-deftest lispm-tractatus-terminal-all-edges-fit-in-both-layouts ()
  "At every width, each visible edge should have one reachable button."
  (let ((ids (number-sequence 0 (1- (length (lispm-tractatus-edges))))))
    (dolist (view '(network matrix))
      (dolist (width '(20 37 64 80 120))
        (let ((diagram (lispm-tractatus-terminal-test--render view width)))
          (should (equal ids (sort (lispm-tractatus-terminal-test--buttons
                                    diagram) :lessp #'<)))
          (should (seq-every-p (lambda (line) (<= (string-width line) width))
                               (split-string diagram "\n"))))))))

(ert-deftest lispm-tractatus-terminal-alias-retains-physical-state ()
  "A cut in BAA belongs to the first child of BA and nowhere else."
  (let ((text (lispm-tractatus-terminal-test--render 'network 80)))
    (dolist (arrow '("b→c" "k→l" "k′⇢l′" "k″→l″"))
      (should (string-search arrow text))))
  (dolist (view '(network matrix))
    (with-temp-buffer
      (insert (lispm-tractatus-terminal-test--render view 44))
      (let* ((pos (text-property-any (point-min) (point-max) 'button-data 84))
             (button (button-at pos))
             chosen)
        (should (equal (button-get button 'help-echo) "k′⇢l′  BAA@31"))
        (should (plist-get (button-get button 'face) :inverse-video))
        (when (eq view 'matrix)
          (should (equal (button-label button) "□")))
        (cl-letf (((symbol-function 'lispm-tractatus-select)
                   (lambda (id) (setq chosen id))))
          (button-activate button)
          (should (eql chosen 84)))))))

(ert-deftest lispm-tractatus-terminal-silence-hides-absent-edges ()
  "Remove the initial gaps and the edited alias from both diagrams."
  (dolist (view '(network matrix))
    (let* ((text (lispm-tractatus-terminal-test--render view 72 t))
           (ids (lispm-tractatus-terminal-test--buttons text)))
      (should-not (string-search "Fehlt" text))
      (should-not (memq 84 ids))
      (should (memq 108 ids))
      (should (memq 31 ids))
      (should (seq-every-p #'lispm-tractatus-initial-p ids))
      (should (= (length ids) 140)))))

(provide 'lispm-tractatus-terminal-test)
;;; lispm-tractatus-terminal-test.el ends here
