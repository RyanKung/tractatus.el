;;; lispm-tractatus-matrix-test.el --- Matrix actions and geometry -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1") (lispm-ui "0.14.5"))

;;; Commentary:

;; Drive the SVG renderer with the reader's real painter and image map.
;; Exercise physical addresses through both branches without a GUI.

;;; Code:

(require 'ert)
(require 'lispm-tractatus-drawing)

(defun lispm-tractatus--test-matrix (size path paired &optional edge facts)
  "Render a SIZE square at PATH with PAIRED status, EDGE and edited FACTS."
  (lispm-tractatus-draw
   (lispm-tractatus-new :index (lispm-tractatus-index "4.001")
                        :view 'matrix :path path :edge (or edge 31)
                        :paired paired :facts facts)
   'en size))

(defun lispm-tractatus--matrix-targets (drawing)
  "Associate each registered action in DRAWING with its image coordinates."
  (cl-loop for spot in (lispm-tractatus-d-targets drawing)
           for action = (plist-get (nth 2 spot) 'action)
           for point = (car (cdar spot))
           collect (cons action point)))

(defun lispm-tractatus--matrix-location (targets action)
  "Check that ACTION exists in TARGETS and return its point."
  (let ((pt (alist-get action targets nil nil #'equal)))
    (should pt)
    pt))

(ert-deftest lispm-tractatus-matrix-keeps-all-visible-edges-editable ()
  "Hit each primary cell in normal and paired views at several sizes."
  (dolist (size '(260 320 480 690))
    (dolist (paired '(t nil))
      (let* ((paths (if paired '("ABAAAA" "BBAAAA") '("AA")))
             (drawing (lispm-tractatus--test-matrix size (car paths) paired))
             (targets (lispm-tractatus--matrix-targets drawing)))
        (dolist (path paths)
          (dotimes (id (length (lispm-tractatus-edges)))
            (let* ((action (list 'edge path id))
                   (pt (lispm-tractatus--matrix-location targets action)))
              (should (equal (lispm-tractatus-hit drawing (car pt) (cdr pt))
                             action)))))))))

(ert-deftest lispm-tractatus-matrix-row-is-source-column-is-target ()
  "The cell for k to l aligns with the k row and l column."
  (let* ((drawing (lispm-tractatus--test-matrix 640 "" nil))
         (targets (lispm-tractatus--matrix-targets drawing))
         (pt (lispm-tractatus--matrix-location targets '(edge "" 31))))
    (should (cl-loop for (action . point) in targets
                     thereis (and (equal action '(node "" 10))
                                  (= (cdr point) (cdr pt)))))
    (should (cl-loop for (action . point) in targets
                     thereis (and (equal action '(node "" 11))
                                  (= (car point) (car pt)))))
    (dolist (id '(84 108))
      (let ((alias (lispm-tractatus--matrix-location targets (list 'edge "" id))))
        (should (> (car alias) (car pt)))
        (should (> (cdr alias) (cdr pt)))))
    (dolist (path '("A" "B" "AA" "AB" "BA" "BB"))
      (should (lispm-tractatus--matrix-location targets (list 'zoom path))))
    (should-not (assoc '(edge "A" 31) targets))
    (should-not (assoc '(edge "B" 31) targets))))

(ert-deftest lispm-tractatus-matrix-paired-branches-have-separate-ancestry ()
  "Each axis letter names the correct branch prefix or its immediate child."
  (let* ((drawing (lispm-tractatus--test-matrix 565 "BBAAAA" t 84))
         (targets (lispm-tractatus--matrix-targets drawing))
         (a (lispm-tractatus--matrix-location targets '(edge "ABAAAA" 84)))
         (b (lispm-tractatus--matrix-location targets '(edge "BBAAAA" 84))))
    (should (< (car a) (car b)))
    (should (< (cdr a) (cdr b)))
    (dolist (path '("ABAAAA" "BBAAAA"))
      (dolist (target (append (cl-loop for i from 1 to (length path)
                                      collect (substring path 0 i))
                              (list (concat path "A") (concat path "B"))))
        (let* ((action (list 'zoom target))
               (pt (lispm-tractatus--matrix-location targets action)))
          (should (equal action (lispm-tractatus-hit drawing (car pt) (cdr pt)))))))))

(defun lispm-tractatus--matrix-test-labels (drawing)
  "Read the labels of DRAWING as strings, including SVG numeric entities."
  (cl-loop for node in (dom-by-tag (lispm-tractatus-d-svg drawing) 'text)
           append (dom-children node)))

(ert-deftest lispm-tractatus-matrix-compares-the-two-cells ()
  "A single edit changes the paired comparison and leaves geometry unchanged."
  (let* ((facts (lispm-tractatus-set nil "ABAAAA" 31 nil))
         (initial (lispm-tractatus--test-matrix 500 "ABAAAA" t))
         (edited (lispm-tractatus--test-matrix 500 "ABAAAA" t 31 facts)))
    (should (equal (lispm-tractatus--matrix-targets initial)
                   (lispm-tractatus--matrix-targets edited)))
    (should (member "=" (lispm-tractatus--matrix-test-labels initial)))
    ;; svg.el may serialize non-ASCII characters as numeric entities.
    (should (cl-intersection
             '("≠" "&#8800;")
             (lispm-tractatus--matrix-test-labels edited)
             :test #'equal))))

(ert-deftest lispm-tractatus-matrix-folds-only-the-rail ()
  "Long paths retain their exact physical addresses at both ends."
  (let* ((suffix (make-string 120 ?B))
         (path (concat "A" suffix))
         (targets (lispm-tractatus--matrix-targets
                   (lispm-tractatus--test-matrix 480 path t))))
    (dolist (branch '("A" "B"))
      (should (lispm-tractatus--matrix-location targets (list 'zoom branch)))
      (should (lispm-tractatus--matrix-location
               targets (list 'edge (concat branch suffix) 31)))
      (should (lispm-tractatus--matrix-location
               targets (list 'zoom (concat branch suffix "B")))))))

(ert-deftest lispm-tractatus-matrix-withdrawn-projection-keeps-its-strokes ()
  "Withdrawing the outer B projection hides its mapping but retains the facts."
  (let* ((facts (lispm-tractatus-set nil "B" -1 nil))
         (before (lispm-tractatus--test-matrix 500 "ABAAAA" t))
         (after (lispm-tractatus--test-matrix 500 "ABAAAA" t 31 facts)))
    (should-not (member "=" (lispm-tractatus--matrix-test-labels after)))
    (should (equal (lispm-tractatus--matrix-targets before)
                   (lispm-tractatus--matrix-targets after)))
    (should (< (length (dom-by-tag (lispm-tractatus-d-svg after) 'polygon))
               (length (dom-by-tag (lispm-tractatus-d-svg before) 'polygon))))))

(provide 'lispm-tractatus-matrix-test)
;;; lispm-tractatus-matrix-test.el ends here
