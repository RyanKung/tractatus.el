;;; lispm-tractatus-reading.el --- State of one Tractatus reading -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; A reading owns one fact tree.  Its camera has a frame path and a
;; visible edge number.  Resolve that pair before testing or editing a
;; fact.  Book order, camera and language are independent dimensions.
;; Keep p and q fixed when tracing the strokes used to talk about them.

;;; Code:

(require 'cl-lib)
(require 'seq)
(require 'subr-x)
(require 'lispm-tractatus-book)
(require 'lispm-tractatus-facts)

(cl-defstruct (lispm-tractatus-reading
               (:constructor lispm-tractatus-new)
               (:conc-name lispm-tractatus-r-))
  "A reading at INDEX in VIEW, with optional LANGUAGE and GERMAN parallel.
PATH is the frame, EDGE a visible number or nil for the page's default.
PAIRED magnifies the two outer branches along a shared suffix.  FACTS
contains the sparse edits.  BASIS gives the first of the two elementary
relations.  NODE is an optional vertex selected in the active frame."
  (index 0) (view 'network) (language 'en) (german t) (path "") edge paired facts
  (basis 24) node)

(defun lispm-tractatus-current (reading)
  "Return the page open in READING."
  (aref (lispm-tractatus-pages) (lispm-tractatus-r-index reading)))

(defun lispm-tractatus--recursive-p (reading)
  "Return non-nil for a passage on recursive depiction in READING."
  (eq (lispm-tractatus-page-scene (lispm-tractatus-current reading)) 'recursion))

(defun lispm-tractatus-selected (reading)
  "Return the active visible edge number in READING.
Use the k to l construction when first examining a recursive depiction."
  (or (lispm-tractatus-r-edge reading)
      (if (lispm-tractatus--recursive-p reading)
          31
        (lispm-tractatus-r-basis reading))))

(defun lispm-tractatus-address (path id)
  "Resolve visible edge ID in frame PATH to (OWNER-PATH . STROKE)."
  (let ((edge (lispm-tractatus-edge-at id)))
    (cons (concat path (lispm-tractatus-edge-suffix edge))
          (lispm-tractatus-edge-owner edge))))

(defun lispm-tractatus-selection (reading)
  "Return the physical address selected in READING."
  (lispm-tractatus-address (lispm-tractatus-r-path reading)
                           (lispm-tractatus-selected reading)))

(defun lispm-tractatus--other (path)
  "Return the other outer projection at the same suffix as PATH."
  (if (string-empty-p path) "B"
    (concat (if (= ?A (aref path 0)) "B" "A") (substring path 1))))

(defun lispm-tractatus--edge-name (id)
  "Name the two ends of visible edge ID."
  (let ((edge (lispm-tractatus-edge-at id)))
    (concat (lispm-tractatus-vertex-label
             (lispm-tractatus-vertex-at (lispm-tractatus-edge-a edge)))
            " → "
            (lispm-tractatus-vertex-label
             (lispm-tractatus-vertex-at (lispm-tractatus-edge-b edge))))))

(defun lispm-tractatus--next-edge (id)
  "Follow ID to a second link, starting with the book's b → c → d path."
  (let* ((edge (lispm-tractatus-edge-at id))
         (source (lispm-tractatus-edge-a edge))
         (target (lispm-tractatus-edge-b edge)))
    (if (= id 24) 9
      (cl-loop with fallback
             for next across (lispm-tractatus-edges)
             when (= target (lispm-tractatus-edge-a next)) do
             (setq fallback (lispm-tractatus-edge-id next))
             (unless (= source (lispm-tractatus-edge-b next))
               (cl-return fallback))
             finally return fallback))))

(defun lispm-tractatus--on-p (reading path id)
  "Read the visible edge ID at PATH in READING, including aliases."
  (pcase-let ((`(,owner . ,stroke) (lispm-tractatus-address path id)))
    (lispm-tractatus-present-p (lispm-tractatus-r-facts reading) owner stroke)))

(defun lispm-tractatus--edit (reading path id on &optional scope)
  "Return a new READING setting visible ID at PATH to ON in SCOPE."
  (let ((copy (copy-lispm-tractatus-reading reading))
        (address (lispm-tractatus-address path id)))
    (setf (lispm-tractatus-r-facts copy)
          (lispm-tractatus-set (lispm-tractatus-r-facts reading)
                               (car address) (cdr address) on scope))
    copy))

(defun lispm-tractatus--alias (suffix owner)
  "Find the visible ID representing OWNER in child SUFFIX, if visible."
  (cl-loop for edge across (lispm-tractatus-edges)
           when (and (= owner (lispm-tractatus-edge-owner edge))
                     (equal suffix (lispm-tractatus-edge-suffix edge)))
           return (lispm-tractatus-edge-id edge)))

(defun lispm-tractatus--focus (reading path id &optional paired node)
  "Move READING to PATH and ID, optionally with PAIRED views and NODE."
  (let ((copy (copy-lispm-tractatus-reading reading)))
    (setf (lispm-tractatus-r-path copy) path
          (lispm-tractatus-r-edge copy) id
          (lispm-tractatus-r-node copy) node
          (lispm-tractatus-r-paired copy) (and paired (not (string-empty-p path))))
    copy))

(defun lispm-tractatus--zoom (reading path)
  "Refocus READING on PATH, retaining the physical stroke when visible."
  (pcase-let* ((`(,owner . ,id) (lispm-tractatus-selection reading))
               (alias (and (= (length owner) (1+ (length path)))
                           (string-prefix-p path owner)
                           (lispm-tractatus--alias (substring owner -1) id))))
    (lispm-tractatus--focus reading path (or alias id)
                           (lispm-tractatus-r-paired reading))))

(defun lispm-tractatus--formula (page)
  "Return the truth mask and expression to trace on PAGE.
Expressions with the same truth conditions may have different structures.
Use the expression discussed in the passage."
  (let ((terms (lispm-tractatus-page-terms page)))
    (pcase (lispm-tractatus-page-id page)
      ((or "4.211" "4.28" "4.3" "4.31" "5.01" "5.134" "5.1362" "6.37")
       '(12 . "p"))
      ("4.465" '(12 . "p ∧ ⊤ = p"))
      ((or "5.1241" "5.2341") '(8 . "p ∧ q"))
      ("5.1311" '(10 . "q"))
      ("5.141" '(8 . "p ∧ q = ¬(¬p ∨ ¬q)"))
      ("5.142" '(15 . "⊤"))
      ("5.253" '(12 . "Ω²p = p"))
      ((or "5.41" "5.474" "5.476") '(14 . "N(N(p, q)) = p ∨ q"))
      ("5.42" '(11 . "p → q = ¬p ∨ q"))
      ("5.441" '(8 . "¬(¬p ∨ ¬q) = p ∧ q"))
      ("5.451" '(1 . "¬(p ∨ q)"))
      ("5.46" '(2 . "¬(p ∨ ¬q)"))
      ("5.5351" '(15 . "p → p"))
      ("6.12" '(15 . "(p ∧ q) ∨ ¬(p ∧ q)"))
      ("6.1201" '(15 . "((p → q) ∧ p) → q"))
      ("6.1203" '(15 . "¬(p ∧ ¬p)"))
      ((or "6.1221" "6.1224") '(15 . "(p ∧ q) → p"))
      ("6.1271" '(15 . "(p ∨ ¬p) ∧ (q ∨ ¬q)"))
      ("6.24" '(12 . "Ω(¬p) = Ω(Ωp)"))
      ("6.241" '(12 . "Ω²(Ω²p) = Ω⁴p"))
      (_ (cond ((memq 'taut terms) '(15 . "p ∨ ¬p"))
               ((memq 'contradiction terms) '(0 . "p ∧ ¬p"))
               ((memq 'chance terms) '(12 . "p"))
               ((memq 'entail terms) '(15 . "(p ∧ q) → p"))
               ((memq 'equal terms) '(12 . "¬¬p = p"))
               ((memq 'nor terms) '(1 . "N(p, q)"))
               ((memq 'disjunction terms) '(14 . "p ∨ q"))
               ((memq 'conjunction terms) '(8 . "p ∧ q"))
               ((memq 'negate terms) '(3 . "¬p"))
               ((memq 'iterate terms) '(12 . "Ω²p = p"))
               (t '(8 . "p ∧ q")))))))

(defun lispm-tractatus--operation (page)
  "Return the four-bit condition for the expression on PAGE."
  (car (lispm-tractatus--formula page)))

(defun lispm-tractatus--truth (reading mask)
  "Evaluate MASK at the two elementary relations of READING."
  (let* ((path (lispm-tractatus-r-path reading))
         (p (lispm-tractatus-r-basis reading))
         (q (lispm-tractatus--next-edge p))
         (bit (+ (if (lispm-tractatus--on-p reading path p) 2 0)
                 (if (lispm-tractatus--on-p reading path q) 1 0))))
    (not (zerop (logand mask (ash 1 bit))))))

(defun lispm-tractatus--inputs (mask)
  "Return all construction edges feeding MASK, in the shared local DAG."
  (let (seen)
    (cl-labels ((visit (goal)
                  (dolist (id (lispm-tractatus-wires))
                    (let ((edge (lispm-tractatus-edge-at id)))
                      (when (and (not (memq id seen))
                                 (eql goal (lispm-tractatus-vertex-mask
                                            (lispm-tractatus-vertex-at
                                             (lispm-tractatus-edge-b edge)))))
                        (push id seen)
                        (visit (lispm-tractatus-vertex-mask
                                (lispm-tractatus-vertex-at
                                 (lispm-tractatus-edge-a edge)))))))))
      (visit mask))
    seen))

(defun lispm-tractatus--symbolic-p (reading)
  "Return non-nil when READING discusses a sign rather than rebinding p."
  (memq (lispm-tractatus-page-scene (lispm-tractatus-current reading))
        '(recursion language logic picture)))

(defun lispm-tractatus--valid-id-p (id)
  "Return non-nil when ID denotes an edge in the visible frame."
  (and (natnump id) (< id (length (lispm-tractatus-edges)))))

(defun lispm-tractatus--valid-reading-p (reading)
  "Return non-nil when all fields of persisted READING are supported."
  (and (lispm-tractatus-reading-p reading)
       (= (length reading) (length (lispm-tractatus-new)))
       (natnump (lispm-tractatus-r-index reading))
       (< (lispm-tractatus-r-index reading) (length (lispm-tractatus-pages)))
       (memq (lispm-tractatus-r-view reading) '(network matrix))
       (memq (lispm-tractatus-r-language reading) '(nil zh ja en de es))
       (booleanp (lispm-tractatus-r-german reading))
       (booleanp (lispm-tractatus-r-paired reading))
       (let ((path (lispm-tractatus-r-path reading))
             (case-fold-search nil))
         (and (stringp path) (not (string-match-p "[^AB]" path))
              (or (not (lispm-tractatus-r-paired reading)) (not (string-empty-p path)))))
       (or (null (lispm-tractatus-r-edge reading))
           (lispm-tractatus--valid-id-p (lispm-tractatus-r-edge reading)))
       (lispm-tractatus--valid-id-p (lispm-tractatus-r-basis reading))
       (let ((node (lispm-tractatus-r-node reading)))
         (or (null node) (and (natnump node) (< node (length (lispm-tractatus-vertices))))))
       (lispm-tractatus-facts-p (lispm-tractatus-r-facts reading))))

(provide 'lispm-tractatus-reading)
;;; lispm-tractatus-reading.el ends here
