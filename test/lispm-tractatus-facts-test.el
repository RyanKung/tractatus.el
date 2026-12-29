;;; lispm-tractatus-facts-test.el --- Tests for recursive readings -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; Compare edits to a single occurrence, an orbit and the whole tree.
;; Count mismatches at arbitrary addresses independently of visible depth.

;;; Code:

(require 'ert)
(require 'lispm-tractatus-facts)

(defun lispm-tractatus-test--check-counts (facts path a b)
  "Check counts A and B in FACTS at PATH and verify each witness."
  (cl-mapc
   (lambda (letter count)
     (should (equal count (lispm-tractatus-differences facts path letter)))
     (let ((witness (lispm-tractatus-mismatch facts path letter)))
       (if (eql count 0)
           (should-not witness)
         (pcase-let ((`(,sign ,object ,id) witness))
           (should (string-prefix-p (concat path (symbol-name letter)) sign))
           (should (equal object (concat path (when (eq letter 'B) "A")
                                         (substring sign (1+ (length path))))))
           (should-not (eq (lispm-tractatus-present-p facts sign id)
                           (lispm-tractatus-present-p facts object id)))))))
   '(A B) (list a b)))

(ert-deftest lispm-tractatus-facts-once-and-everywhere ()
  "Distinguish a local change, an A orbit, and a global edit."
  (let* ((path "AAAAA")
         (point (lispm-tractatus-set nil path 31 nil))
         (series (lispm-tractatus-set point path 31 nil 'orbit))
         (global (lispm-tractatus-set series path 31 nil 'global)))
    (lispm-tractatus-test--check-counts nil "" 0 0)
    (lispm-tractatus-test--check-counts point "" 2 1)
    (lispm-tractatus-test--check-counts point path 1 0)
    (lispm-tractatus-test--check-counts series "" 0 'infinite)
    (lispm-tractatus-test--check-counts series "B" 0 0)
    (lispm-tractatus-test--check-counts global "" 0 0)
    (should (equal (lispm-tractatus-mismatch point "" 'A) '("AAAAA" "AAAA" 31)))
    (should (equal (lispm-tractatus-mismatch point "" 'B) '("BAAAA" "AAAAA" 31)))
    (should (lispm-tractatus-present-p point "" 31))
    (should-not (lispm-tractatus-present-p series "" 31))
    (should (lispm-tractatus-present-p series "BAAAA" 31))
    (should-not (lispm-tractatus-present-p global "BAAAA" 31))
    (should-not (lispm-tractatus-set global "" 31 t 'global))))

(ert-deftest lispm-tractatus-facts-paired-branches ()
  "Restoring both occurrences makes B agree and moves the next gap in A."
  (let* ((all (lispm-tractatus-set nil "" 31 nil 'global))
         (first (lispm-tractatus-set all "AAAAA" 31 t))
         (pair (lispm-tractatus-set first "BAAAA" 31 t))
         (extra (lispm-tractatus-set pair "ABAAAA" 31 t)))
    (lispm-tractatus-test--check-counts first "" 2 1)
    (lispm-tractatus-test--check-counts pair "" 3 0)
    (lispm-tractatus-test--check-counts extra "" 3 1)
    (should (equal (lispm-tractatus-mismatch extra "" 'B)
                   '("BBAAAA" "ABAAAA" 31)))
    (should (equal (lispm-tractatus-set extra "B" 31 nil 'global) all))))

(ert-deftest lispm-tractatus-facts-orbits-strip-only-leading-as ()
  "An A orbit crosses each B-prefixed subtree at most once."
  (let* ((all (lispm-tractatus-set nil "" 31 nil 'global))
         (orbit (lispm-tractatus-set all "AABA" 31 t 'orbit))
         (deep (make-string 2048 ?A)))
    (dolist (address (list "BA" "ABA" "AABA" (concat deep "BA")))
      (should (lispm-tractatus-present-p orbit address 31)))
    (dolist (address '("" "A" "B" "BAA" "BBA"))
      (should-not (lispm-tractatus-present-p orbit address 31)))
    (lispm-tractatus-test--check-counts orbit deep 0 'infinite)
    (lispm-tractatus-test--check-counts orbit "B" 2 1)
    (lispm-tractatus-test--check-counts orbit "BA" 1 0)
    (let* ((path (concat deep "BA"))
           (except (lispm-tractatus-set orbit path 31 nil)))
      (lispm-tractatus-test--check-counts except "" 2 'infinite)
      (should (equal (lispm-tractatus-set except "BA" 31 t 'orbit) orbit)))))

(ert-deftest lispm-tractatus-facts-tail-survives-finite-repairs ()
  "Return the next real witness after an arbitrary number of repairs."
  (let ((facts (lispm-tractatus-set nil "" 31 nil 'orbit)))
    (dotimes (depth 32)
      (let ((path (concat "B" (make-string depth ?A))))
        (setq facts (lispm-tractatus-set facts path 31 nil))))
    (should (eq 'infinite (lispm-tractatus-differences facts "" 'B)))
    (should (equal (lispm-tractatus-mismatch facts "" 'B)
                   (list (concat "B" (make-string 32 ?A))
                         (make-string 33 ?A) 31)))))

(ert-deftest lispm-tractatus-facts-global-edits-preserve-unrelated-facts ()
  "Projection flags and ordinary links do not enter the comparison."
  (let* ((flag (lispm-tractatus-set nil "A" -1 nil))
         (local (lispm-tractatus-set flag "A" 32 t))
         (before (prin1-to-string local))
         (one (lispm-tractatus-set local "A" 31 nil 'global))
         (two (lispm-tractatus-set one "A" 12 nil 'orbit))
         (after (lispm-tractatus-set two "A" 31 t 'global)))
    (should (equal (prin1-to-string local) before))
    (should (equal (lispm-tractatus-set after "A" 12 t 'orbit) local))
    (should-not (lispm-tractatus-present-p after "A" -1))
    (should (lispm-tractatus-present-p after "A" 32))
    (should-not (lispm-tractatus-present-p after "B" 32))
    (should (equal (lispm-tractatus-set after "" 32 t 'global) after))
    (should (equal (lispm-tractatus-set after "" -1 nil 'orbit) after))
    (lispm-tractatus-test--check-counts local "" 0 0)
    (lispm-tractatus-test--check-counts after "" 0 'infinite)))

(ert-deftest lispm-tractatus-facts-every-structural-id-round-trips ()
  "Compare all 24 wires and both κ inputs across a save and restore."
  (let* ((strokes (lispm-tractatus-strokes))
         (all (cl-reduce (lambda (facts id)
                           (lispm-tractatus-set facts "B" id nil))
                         strokes :initial-value nil))
         (saved (read (prin1-to-string all))))
    (should (lispm-tractatus-facts-p saved))
    (lispm-tractatus-test--check-counts saved "" 26 26)
    (should (equal (lispm-tractatus-mismatch saved "" 'A)
                   (list "AB" "B" (car strokes))))
    (dolist (id strokes)
      (let ((global (lispm-tractatus-set saved "A" id nil 'global)))
        (lispm-tractatus-test--check-counts global "" 25 25)
        (should-not (lispm-tractatus-present-p global "ABABAB" id))))))

(ert-deftest lispm-tractatus-facts-validate-persisted-addresses ()
  "Reject invalid aliases, rule bits, paths, and duplicate keys."
  (should (lispm-tractatus-facts-p nil))
  (let* ((all (lispm-tractatus-set nil "B" 141 nil 'global))
         (orbit (lispm-tractatus-set all "AABB" 31 nil 'orbit))
         (one (lispm-tractatus-set orbit "AABB" 31 t)))
    (should (lispm-tractatus-facts-p (read (prin1-to-string one)))))
  (dolist (bad (list '("A") '(("A" . 0)) '(("A" . 1) ("A" . 1))
                     '(("b" . 1)) '(("*" . 1)) '(("*A" . 4294967296))
                     '(("**" . 2)) '(("*BBB" . -1)) '(("A" . "X"))
                     (list (cons "A" (ash 1 85)))))
    (should-not (lispm-tractatus-facts-p bad)))
  (should-error (lispm-tractatus-set nil "a" 31 nil)
                :type 'lispm-tractatus-invalid-address)
  (should-error (lispm-tractatus-set nil "AA" 84 nil)
                :type 'lispm-tractatus-invalid-address)
  (should-error (lispm-tractatus-differences nil "" 'C)
                :type 'lispm-tractatus-invalid-address))

(provide 'lispm-tractatus-facts-test)
;;; lispm-tractatus-facts-test.el ends here
