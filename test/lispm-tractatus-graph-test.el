;;; lispm-tractatus-graph-test.el --- World data invariants -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; Check indexing, truth conditions, and the shared identities of the
;; visible strokes when crossing the boundary of a child frame.

;;; Code:

(require 'ert)
(require 'lispm-tractatus-graph)

(ert-deftest lispm-tractatus-graph-indices-are-unique ()
  "Every edge joins a unique ordered pair of existing vertices."
  (let ((vertices (lispm-tractatus-vertices))
        (edges (lispm-tractatus-edges))
        (pairs (make-hash-table :test #'equal)))
    (should (= 60 (length vertices)))
    (should (= 149 (length edges)))
    (cl-loop for vertex across vertices for index from 0 do
             (should (= index (lispm-tractatus-vertex-id vertex)))
             (should (floatp (lispm-tractatus-vertex-x vertex)))
             (should (floatp (lispm-tractatus-vertex-y vertex))))
    (cl-loop for edge across edges for index from 0
             for a = (lispm-tractatus-edge-a edge)
             for b = (lispm-tractatus-edge-b edge)
             for pair = (cons a b) do
             (should (= index (lispm-tractatus-edge-id edge)))
             (should (floatp (lispm-tractatus-edge-arc edge)))
             (should (<= 0 (lispm-tractatus-edge-layer edge) 3))
             (should (lispm-tractatus-vertex-at a))
             (should (lispm-tractatus-vertex-at b))
             (should (/= a b))
             (should-not (gethash pair pairs))
             (puthash pair t pairs))
    (should-error (lispm-tractatus-vertex-at 60) :type 'args-out-of-range)
    (should-error (lispm-tractatus-edge-at 149) :type 'args-out-of-range)))

(ert-deftest lispm-tractatus-graph-initial-facts ()
  "Exactly eight everyday edges are missing before edits."
  (should (equal (cl-loop for id below (length (lispm-tractatus-edges))
                          unless (lispm-tractatus-initial-p id) collect id)
                 (number-sequence 32 39)))
  (should (equal (lispm-tractatus-vertex-label (lispm-tractatus-vertex-at 24))
                 "κ"))
  (should (equal (cl-set-difference (lispm-tractatus-strokes)
                                    (lispm-tractatus-wires))
                 '(139 141)))
  (dolist (id '(139 141))
    (let ((edge (lispm-tractatus-edge-at id)))
      (should (= 24 (lispm-tractatus-edge-b edge)))
      (should (equal "" (lispm-tractatus-edge-suffix edge)))
      (should (= id (lispm-tractatus-edge-owner edge))))))

(ert-deftest lispm-tractatus-graph-preserves-truth-functions ()
  "Each local derived formula is the joint denial of its inputs."
  (let ((parents (make-vector 16 nil)))
    (should (= 24 (length (lispm-tractatus-wires))))
    (should (= 26 (length (lispm-tractatus-strokes))))
    (dolist (id (lispm-tractatus-wires))
      (let* ((edge (lispm-tractatus-edge-at id))
             (a (lispm-tractatus-vertex-at (lispm-tractatus-edge-a edge)))
             (b (lispm-tractatus-vertex-at (lispm-tractatus-edge-b edge))))
        (push (lispm-tractatus-vertex-mask a)
              (aref parents (lispm-tractatus-vertex-mask b)))))
    (dotimes (mask 16)
      (let ((inputs (aref parents mask)))
        (should (stringp (lispm-tractatus-mask-name mask)))
        (if (memq mask '(10 12))
            (should-not inputs)
          (should inputs)
          (should (= mask (logand 15 (lognot (apply #'logior inputs))))))))
    (should (equal "p" (lispm-tractatus-mask-name 12)))
    (should (equal "q" (lispm-tractatus-mask-name 10)))
    (should (equal "⊥" (lispm-tractatus-mask-name 0)))
    (should (equal "⊤" (lispm-tractatus-mask-name 15)))))

(ert-deftest lispm-tractatus-graph-visible-strokes-have-stable-owners ()
  "Each copied construction arrow resolves to the same slot as its source."
  (let ((addresses (make-hash-table :test #'equal)))
    (cl-loop for edge across (lispm-tractatus-edges)
             for owner = (lispm-tractatus-edge-owner edge)
             for suffix = (lispm-tractatus-edge-suffix edge)
             for address = (cons suffix owner) do
             (should-not (gethash address addresses))
             (puthash address (lispm-tractatus-edge-id edge) addresses)
             (if (equal suffix "")
                 (should (= (lispm-tractatus-edge-id edge) owner))
               (should (memq owner (lispm-tractatus-wires)))
               (let ((source (lispm-tractatus-edge-at owner)))
                 (dolist (end '(lispm-tractatus-edge-a lispm-tractatus-edge-b))
                   (let ((copy (lispm-tractatus-vertex-at (funcall end edge)))
                         (base (lispm-tractatus-vertex-at (funcall end source))))
                     (should (equal (lispm-tractatus-vertex-suffix copy) suffix))
                     (should (= (lispm-tractatus-vertex-mask copy)
                                (lispm-tractatus-vertex-mask base))))))))
    (dolist (owner (lispm-tractatus-wires))
      (dolist (suffix '("" "A" "B"))
        (should (gethash (cons suffix owner) addresses))))
    (should (= 84 (gethash '("A" . 31) addresses)))
    (should (= 108 (gethash '("B" . 31) addresses)))))

(provide 'lispm-tractatus-graph-test)
;;; lispm-tractatus-graph-test.el ends here
