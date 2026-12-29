;;; lispm-tractatus-drawing-test.el --- Inspect the reader's image maps -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1") (lispm-ui "0.14.5"))

;;; Commentary:

;; Drive the registered hit maps and the same dispatch used by a GUI
;; event.  A batch run needs neither a frame server nor desktop packages.

;;; Code:

(require 'ert)
(require 'lispm-tractatus)

(defun lispm-tractatus-test--action (drawing action)
  "Locate ACTION in DRAWING and verify its pixel is clickable."
  (let* ((target (seq-find (lambda (spot)
                             (equal action (plist-get (nth 2 spot) 'action)))
                           (lispm-tractatus-d-targets drawing)))
         (point (car (cdar target))))
    (should point)
    (should (stringp (plist-get (nth 2 target) 'help-echo)))
    (let ((actual (lispm-tractatus-hit drawing (car point) (cdr point))))
      (should (equal actual action))
      actual)))

(defun lispm-tractatus-test--hit (reading action)
  "Render READING and verify that it offers a clickable ACTION."
  (lispm-tractatus-test--action (lispm-tractatus-draw reading 'en 594) action))

(ert-deftest lispm-tractatus-drawing-contours-preserve-branch-addresses ()
  "Each ancestor and both children are clickable in each magnified branch."
  (let ((reading (lispm-tractatus-new :index (lispm-tractatus-index "4.001")
                                       :path "ABAAAA" :paired t)))
    (dolist (size '(320 594))
      (let ((drawing (lispm-tractatus-draw reading 'en size)))
        (dolist (path '("ABAAAA" "BBAAAA"))
          (cl-loop for n from 1 to (length path) do
                   (lispm-tractatus-test--action drawing
                                                  (list 'zoom (substring path 0 n))))
          (dolist (suffix '("A" "B"))
            (lispm-tractatus-test--action drawing (list 'zoom (concat path suffix))))
          (lispm-tractatus-test--action drawing (list 'edge path 31)))))))

(ert-deftest lispm-tractatus-drawing-handle-wins-at-crossings ()
  "A selected midpoint remains editable above miniatures and dense nodes."
  (dolist (id '(58 72 74 143))
    (let ((reading (lispm-tractatus-new :index (lispm-tractatus-index "4.001")
                                         :edge id :path "ABAAAA" :paired t)))
      (let ((drawing (lispm-tractatus-draw reading 'en 320)))
        (dolist (path '("ABAAAA" "BBAAAA"))
          (lispm-tractatus-test--action drawing (list 'edge path id)))))))

(ert-deftest lispm-tractatus-drawing-paired-edit-and-swap ()
  "An edit via the other half of the matrix keeps both paths magnified."
  (let ((lispm-tractatus-state-file nil))
    (with-temp-buffer
      (lispm-tractatus-mode)
      (lispm-tractatus-goto "4.001")
      (lispm-tractatus-zoom "ABAAAA")
      (lispm-tractatus-pair)
      (dolist (path '("ABAAAA" "BBAAAA"))
        (lispm-tractatus--dispatch
         (lispm-tractatus-test--hit lispm-tractatus--reading (list 'edge path 31)))
        (should (equal path (lispm-tractatus--path)))
        (should (lispm-tractatus-r-paired lispm-tractatus--reading))
        (should-not (lispm-tractatus--on-p lispm-tractatus--reading path 31))
        (lispm-tractatus-view))
      (let ((facts (lispm-tractatus-r-facts lispm-tractatus--reading)))
        (should (= 0 (lispm-tractatus-differences facts "" 'B)))
        (should (> (lispm-tractatus-differences facts "" 'A) 0))))))

(ert-deftest lispm-tractatus-drawing-local-counterpart ()
  "Editing a depicted stroke keeps the parent open and preserves identity."
  (let ((lispm-tractatus-state-file nil))
    (with-temp-buffer
      (lispm-tractatus-mode)
      (lispm-tractatus-goto "2.1514")
      (lispm-tractatus--dispatch
       (lispm-tractatus-test--hit lispm-tractatus--reading '(counterpart "A" 31)))
      (should (equal (lispm-tractatus--path) ""))
      (should (= (lispm-tractatus-selected lispm-tractatus--reading) 84))
      (lispm-tractatus--dispatch
       (lispm-tractatus-test--hit lispm-tractatus--reading '(zoom "A")))
      (should (= 31 (lispm-tractatus-selected lispm-tractatus--reading)))
      (should-not (lispm-tractatus--on-p lispm-tractatus--reading "A" 31))
      (should (lispm-tractatus--on-p lispm-tractatus--reading "" 31)))))

(ert-deftest lispm-tractatus-drawing-projection-and-junction ()
  "Disable a projection and cut a junction independently of the fact it depicts."
  (let ((lispm-tractatus-state-file nil))
    (with-temp-buffer
      (lispm-tractatus-mode)
      (lispm-tractatus-goto "4.001")
      (lispm-tractatus-project ?B)
      (should (string-search "Unmapped" (lispm-tractatus--conjunction
                                         lispm-tractatus--reading)))
      (should (lispm-tractatus--on-p lispm-tractatus--reading "B" 31))
      (lispm-tractatus-project ?B)
      (lispm-tractatus-select 141)
      (lispm-tractatus-toggle)
      (should (string-search "Incomplete sign" (lispm-tractatus--conjunction
                                                lispm-tractatus--reading)))
      (should (= 0 (lispm-tractatus-differences
                    (lispm-tractatus-r-facts lispm-tractatus--reading) "" 'B))))))

(ert-deftest lispm-tractatus-drawing-logic-reads-the-selected-facts ()
  "Use the two physical links as inputs to the truth conditions."
  (let* ((r (lispm-tractatus-new))
         (cut (lispm-tractatus--edit r "" 9 nil)))
    (should (eql 9 (lispm-tractatus--next-edge 24)))
    (should (lispm-tractatus--truth r 11))
    (should-not (lispm-tractatus--truth cut 11))
    (should (lispm-tractatus--truth cut 15))
    (should-not (lispm-tractatus--truth cut 0))
    (dolist (id (number-sequence 0 148))
      (should (lispm-tractatus--valid-id-p (lispm-tractatus--next-edge id))))))

(ert-deftest lispm-tractatus-drawing-plate-preserves-short-slices-and-links ()
  "Cover the last eight pixels and keep the following row beside the legend."
  (let* ((image '(image :type svg :ascent center :map ((region))))
         (link (propertize "Follow" 'help-echo "Move to 4.001"))
         (rows (list '(32 . "Title") '(30 . "Body") (cons 24 link))))
    (with-temp-buffer
      (lispm-tractatus--plate image 70 6 rows 12 "Legend")
      (goto-char (point-min))
      (dolist (band '((slice 0 0 70 32) (slice 0 32 70 30) (slice 0 62 70 8)))
        (let ((spec (get-text-property (1+ (point)) 'display)))
          (should (equal band (car spec)))
          (should (eq image (cadr spec))))
        (forward-line 1))
      (should (search-forward "Legend" (line-end-position) t))
      (should (search-forward "Follow" (line-end-position) t))
      (should (equal "Move to 4.001" (get-text-property (1- (point)) 'help-echo)))
      (should-not (search-forward "Follow" nil t)))))

(provide 'lispm-tractatus-drawing-test)
;;; lispm-tractatus-drawing-test.el ends here
