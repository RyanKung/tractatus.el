;;; lispm-tractatus-facts.el --- Recursive facts and projection truth -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; Each entry in a reading is (KEY . MASK).  A set bit toggles the state
;; inherited from the next wider scope.  Bit zero represents the projection
;; at that address.  Bit i+1 represents the canonical stroke i.  A key can
;; denote one path, an entire A orbit (*BA covers BA, ABA, AABA, ...), or
;; the whole tree (**).  The empty reading is nil.  A new edit never mutates
;; a previous reading, so undo can keep the original value directly.
;;
;; At any path P the sign A compares PAs with Ps, and B compares PBs
;; with PAs, for every finite suffix s.  Initial states and global edits
;; cancel.  After the first B in either prefix, an orbit can meet that
;; subtree only once.  Before that B, every orbit repeats indefinitely.
;; The resulting count and witness are independent of rendering depth.

;;; Code:

(require 'cl-lib)
(require 'lispm-tractatus-graph)

(define-error 'lispm-tractatus-invalid-address "Invalid Tractatus address")

(defun lispm-tractatus--fact-bit (id)
  "Return the bit representing canonical stroke ID, or projection -1."
  (ash 1 (1+ id)))

(defconst lispm-tractatus--stroke-bits
  (cl-reduce #'logior (lispm-tractatus-strokes)
             :key #'lispm-tractatus--fact-bit :initial-value 0)
  "Mask of the 24 construction strokes and both inputs to κ.")

(defconst lispm-tractatus--local-bits
  (cl-loop with bits = 1
           for edge across (lispm-tractatus-edges)
           for id = (lispm-tractatus-edge-id edge)
           when (= id (lispm-tractatus-edge-owner edge))
           do (setq bits (logior bits (lispm-tractatus--fact-bit id)))
           finally return bits)
  "Mask of locally owned strokes and the local projection.")

(defun lispm-tractatus--fact-path-p (path)
  "Return non-nil if PATH is a possibly empty string of A and B."
  (let ((case-fold-search nil))
    (and (stringp path) (not (string-match-p "[^AB]" path)))))

(defun lispm-tractatus--fact-key-mask (key)
  "Return the permitted bit mask for KEY, or zero for a malformed key."
  (let ((case-fold-search nil))
    (cond
     ((lispm-tractatus--fact-path-p key) lispm-tractatus--local-bits)
     ((and (stringp key)
           (string-match-p "\\`\\*\\(?:\\*\\|B[AB]*\\)?\\'" key))
      lispm-tractatus--stroke-bits)
     (t 0))))

(defun lispm-tractatus-facts-p (value)
  "Return non-nil if VALUE is a valid saved reading of the fact tree.
Reject duplicate keys, child aliases, and nonstructural rule edits."
  (and (proper-list-p value)
       (let ((seen (make-hash-table :test #'equal)))
         (cl-loop for entry in value
                  always
                  (and (consp entry)
                       (let ((key (car entry))
                             (mask (cdr entry)))
                         (and (integerp mask)
                              (> mask 0)
                              (= mask (logand mask (lispm-tractatus--fact-key-mask key)))
                              (not (gethash key seen))
                              (puthash key t seen))))))))

(defun lispm-tractatus--orbit-base (path)
  "Return PATH stripped of leading As, the shortest address in its orbit."
  (substring path (or (string-search "B" path) (length path))))

(defun lispm-tractatus--orbit-key (path)
  "Return the key for the A orbit through PATH."
  (concat "*" (lispm-tractatus--orbit-base path)))

(defun lispm-tractatus--fact-mask (facts key)
  "Return the edit mask in FACTS at KEY, defaulting to zero."
  (or (cdr (assoc-string key facts)) 0))

(defun lispm-tractatus-present-p (facts path id)
  "Read FACTS at PATH for canonical edge ID or projection -1.
Return t when present and nil when absent.  Resolve any child alias
into its owning path and canonical edge before calling this function."
  (let ((initial (or (= id -1) (lispm-tractatus-initial-p id))))
    (if (null facts)
        initial
      (let ((changes (logxor (lispm-tractatus--fact-mask facts "**")
                             (lispm-tractatus--fact-mask
                              facts (lispm-tractatus--orbit-key path))
                             (lispm-tractatus--fact-mask facts path))))
        (if (zerop (logand changes (lispm-tractatus--fact-bit id)))
            initial
          (not initial))))))

(defun lispm-tractatus--scope-includes-p (key scope target)
  "Return non-nil if KEY is covered by SCOPE rooted at TARGET."
  (pcase scope
    ('global t)
    ('orbit (equal target (if (string-prefix-p "*" key)
                              key
                            (lispm-tractatus--orbit-key key))))
    (_ (equal key target))))

(defun lispm-tractatus--clear-bit (facts scope target bit)
  "Remove BIT from FACTS in SCOPE at TARGET, preserving all other bits."
  (cl-loop for (key . mask) in facts
           for new = (if (lispm-tractatus--scope-includes-p key scope target)
                         (logand mask (lognot bit))
                       mask)
           unless (zerop new) collect (cons key new)))

(defun lispm-tractatus-set (facts path id on &optional scope)
  "Return FACTS with canonical stroke ID at PATH set to ON.
SCOPE is nil or `point' for one occurrence, `orbit' for every leading-A
variant of PATH, or `global' for all addresses.  Replacing a rule clears
its narrower exceptions for ID only.  Ordinary world edges and projection
flags (ID -1) accept point edits only.  FACTS remains unchanged."
  (unless (and (lispm-tractatus--fact-path-p path)
               (integerp id) (<= -1 id) (< id (length (lispm-tractatus-edges)))
               (/= 0 (logand lispm-tractatus--local-bits
                             (lispm-tractatus--fact-bit id)))
               (memq scope '(nil point orbit global)))
    (signal 'lispm-tractatus-invalid-address (list path id scope)))
  (if (and (memq scope '(orbit global)) (not (memq id (lispm-tractatus-strokes))))
      facts
    (let* ((target (pcase scope
                     ('global "**")
                     ('orbit (lispm-tractatus--orbit-key path))
                     (_ path)))
           (bit (lispm-tractatus--fact-bit id))
           (remaining (lispm-tractatus--clear-bit facts scope target bit)))
      (unless (eq (and on t) (lispm-tractatus-present-p remaining path id))
        (let ((entry (assoc-string target remaining)))
          (if entry
              (setcdr entry (logior bit (cdr entry)))
            (push (cons target bit) remaining))))
      (sort remaining :key #'car :lessp #'string<))))

(defun lispm-tractatus--fold-prefix (table prefix key bits)
  "Toggle BITS under the suffix of KEY in TABLE when PREFIX matches.
Both endpoints of a comparison may contribute to the same suffix."
  (when (string-prefix-p prefix key)
    (let ((suffix (substring key (length prefix))))
      (puthash suffix (logxor bits (gethash suffix table 0)) table))))

(defun lispm-tractatus--collect-deltas (facts sign object)
  "Return finite and repeating masks comparing SIGN and OBJECT in FACTS.
Each point edit contributes at most one suffix per side.  A rule can
also contribute one infinite family when only one prefix contains B."
  (let ((finite (make-hash-table :test #'equal))
        (tails (make-hash-table :test #'equal))
        (left (lispm-tractatus--orbit-base sign))
        (right (lispm-tractatus--orbit-base object)))
    (pcase-dolist (`(,key . ,mask) facts)
      (let ((bits (logand mask lispm-tractatus--stroke-bits)))
        (unless (or (zerop bits) (equal key "**"))
          (if (string-prefix-p "*" key)
              (let ((base (substring key 1)))
                (unless (equal left "")
                  (lispm-tractatus--fold-prefix finite left base bits))
                (unless (equal right "")
                  (lispm-tractatus--fold-prefix finite right base bits))
                (unless (eq (equal left "") (equal right ""))
                  (puthash base bits tails)))
            (lispm-tractatus--fold-prefix finite sign key bits)
            (lispm-tractatus--fold-prefix finite object key bits)))))
    ;; Every tail needs just one additional candidate, its shortest
    ;; suffix without any finite exceptions.  Zero is a stored mask.
    (maphash (lambda (base _)
               (let ((suffix base))
                 (while (gethash suffix finite)
                   (setq suffix (concat "A" suffix)))
                 (puthash suffix 0 finite)))
             tails)
    (cons finite tails)))

(defun lispm-tractatus--earlier-suffix-p (suffix best)
  "Return non-nil if SUFFIX precedes BEST in length then lexical order."
  (or (null best)
      (< (length suffix) (length best))
      (and (= (length suffix) (length best)) (string< suffix best))))

(defun lispm-tractatus--compare (facts path letter)
  "Return the count and first witness for LETTER at PATH in FACTS."
  (unless (and (lispm-tractatus--fact-path-p path) (memq letter '(A B)))
    (signal 'lispm-tractatus-invalid-address (list path letter)))
  (let* ((sign (concat path (symbol-name letter)))
         (object (if (eq letter 'A) path (concat path "A")))
         (deltas (lispm-tractatus--collect-deltas facts sign object))
         (tails (cdr deltas))
         (count 0)
         best id)
    (maphash
     (lambda (suffix mask)
       (let* ((base (lispm-tractatus--orbit-base suffix))
              (bits (logxor mask (gethash base tails 0))))
         (cl-incf count (logcount bits))
         (when (and (not (zerop bits))
                    (lispm-tractatus--earlier-suffix-p suffix best))
           (setq best suffix
                 id (cl-find-if
                     (lambda (edge)
                       (/= 0 (logand bits (lispm-tractatus--fact-bit edge))))
                     (lispm-tractatus-strokes))))))
     (car deltas))
    (cons (if (zerop (hash-table-count tails)) count 'infinite)
          (when best (list (concat sign best) (concat object best) id)))))

(defun lispm-tractatus-differences (facts path letter)
  "Count mismatched strokes of LETTER at PATH in FACTS across all depths.
LETTER is the symbol A or B.  Return zero for agreement, an exact number
for finitely many mismatches, or `infinite'.  Read projection availability
separately with `lispm-tractatus-present-p' and ID -1."
  (car (lispm-tractatus--compare facts path letter)))

(defun lispm-tractatus-mismatch (facts path letter)
  "Return the first mismatch of LETTER at PATH in FACTS, or nil.
Return (SIGN OBJECT ID) with full addresses, ordered by suffix length,
then by suffix lexically, then by canonical stroke ID."
  (cdr (lispm-tractatus--compare facts path letter)))

(provide 'lispm-tractatus-facts)
;;; lispm-tractatus-facts.el ends here
