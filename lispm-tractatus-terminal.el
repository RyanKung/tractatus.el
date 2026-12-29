;;; lispm-tractatus-terminal.el --- Text diagrams for Tractatus  -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; Both layouts use the same sparse rows.  Every selectable entry carries
;; its visible edge number for the reader, while the state of that entry
;; comes from its physical address.  The printed arrows and matrix cells
;; remain usable with TAB and RET without image or mouse support.

;;; Code:

(require 'button)
(require 'cl-lib)
(require 'seq)
(require 'lispm-tractatus-book)
(require 'lispm-tractatus-facts)
(require 'lispm-tractatus-graph)

(declare-function lispm-tractatus-select "lispm-tractatus" (id))

(defun lispm-tractatus--terminal-vertex (id)
  "Return the printable label of vertex ID, including any prime."
  (lispm-tractatus-vertex-label (lispm-tractatus-vertex-at id)))

(defun lispm-tractatus--terminal-mark (on matrix)
  "Return the symbol for state ON in a MATRIX or a list of arrows."
  (if matrix (if on "■" "□") (if on "→" "⇢")))

(defun lispm-tractatus--terminal-button (edge on owner matrix selected)
  "Make a button for EDGE in state ON at path OWNER.
Use the MATRIX symbol or a full arrow and emphasize SELECTED entries."
  (let* ((id (lispm-tractatus-edge-id edge))
         (arrow (concat (lispm-tractatus--terminal-vertex
                         (lispm-tractatus-edge-a edge))
                        (lispm-tractatus--terminal-mark on nil)
                        (lispm-tractatus--terminal-vertex
                         (lispm-tractatus-edge-b edge))))
         (label (if matrix (lispm-tractatus--terminal-mark on t) arrow)))
    (make-text-button
     label nil 'action #'lispm-tractatus-select 'button-data id
     'follow-link t 'face (cond (selected '(:inverse-video t :weight bold))
                                (on 'default)
                                (t 'shadow))
     'help-echo (format "%s  %s@%d" arrow owner
                        (lispm-tractatus-edge-owner edge)))))

(defun lispm-tractatus--terminal-rows (path selection facts matrix silent)
  "Group buttons for FACTS at PATH by source and destination.
Highlight SELECTION in either MATRIX or network form.  On a SILENT
page leave only the edges that hold."
  (let ((rows (make-vector (length (lispm-tractatus-vertices)) nil)))
    (cl-loop for edge across (lispm-tractatus-edges)
             for source = (lispm-tractatus-edge-a edge)
             for target = (lispm-tractatus-edge-b edge)
             for owner = (concat path (lispm-tractatus-edge-suffix edge))
             for on = (lispm-tractatus-present-p
                       facts owner (lispm-tractatus-edge-owner edge))
             for selected = (eql selection (lispm-tractatus-edge-id edge))
             when (or on (not silent))
             do (push (cons target (lispm-tractatus--terminal-button
                                    edge on owner matrix selected))
                      (aref rows source)))
    rows))

(defun lispm-tractatus--terminal-lines (items width)
  "Pack ITEMS into lines of at most WIDTH columns without splitting buttons."
  (let ((line "") lines)
    (dolist (item items)
      (if (or (equal line "")
              (> (+ (string-width line) (string-width item) 2) width))
          (progn
            (unless (equal line "") (push line lines))
            (setq line item))
        (setq line (concat line "  " item))))
    (reverse (if (equal line "") lines (cons line lines)))))

(defun lispm-tractatus--terminal-network (rows width)
  "Arrange each source in ROWS as an adjacency list within WIDTH."
  (let* ((lines (cl-loop for row across rows when row
                         append (lispm-tractatus--terminal-lines
                                 (mapcar #'cdr (reverse row)) width)))
         (stride (+ 3 (cl-reduce #'max lines :key #'string-width
                                 :initial-value 1)))
         (columns (max 1 (/ (+ width 3) stride))))
    (mapconcat
     (lambda (group)
       (string-trim-right
        (mapconcat (lambda (line)
                     (concat line (make-string (- stride (string-width line)) ?\s)))
                   group)))
     (seq-partition lines columns) "\n")))

(defun lispm-tractatus--terminal-matrix (rows width selection)
  "Print ROWS in bands of WIDTH columns and mark the axes of SELECTION.
The two header rows show the prime and letter of each destination.
When a band covers only part of the matrix, omit empty source rows."
  (let* ((ids (number-sequence 0 (1- (length rows))))
         (labels (mapcar #'lispm-tractatus--terminal-vertex ids))
         (margin (cl-reduce #'max labels :key #'string-width))
         (empty (propertize "·" 'face 'shadow))
         (edge (and selection (lispm-tractatus-edge-at selection)))
         (step (cl-reduce #'max '("■" "□" "·" "′" "″" "α")
                          :key #'string-width))
         (count (max 1 (/ (- width margin 2) step))))
    (cl-labels
        ((pad (s size) (concat (make-string (- size (string-width s)) ?\s) s))
         (line (label cells)
           (concat (pad label margin) " |"
                   (mapconcat (lambda (cell) (pad cell step)) cells)))
         (mark (text match)
           (if match (propertize text 'face 'highlight) text))
         (header (columns)
           (let ((names
                  (cl-loop for id in columns
                           collect (mark (nth id labels)
                                         (and edge (= (lispm-tractatus-edge-b edge) id))))))
             (concat (line "" (mapcar (lambda (s) (substring s 1)) names))
                     "\n" (line "" (mapcar (lambda (s) (substring s 0 1)) names)))))
         (band (columns)
           (let ((body
                  (cl-loop for row across rows for label in labels for id from 0
                           for cells = (mapcar (lambda (column) (alist-get column row empty))
                                               columns)
                           when (or (>= count (length rows))
                                    (seq-some (lambda (col) (assq col row)) columns))
                           collect (line (mark label
                                               (and edge (= (lispm-tractatus-edge-a edge) id)))
                                         cells))))
             (string-join (cons (header columns) body) "\n"))))
      (mapconcat #'band (seq-partition ids count) "\n\n"))))

(defun lispm-tractatus-terminal (page language path edge-id facts view width)
  "Return the diagram for PAGE in LANGUAGE at PATH, with EDGE-ID selected.
Read FACTS for the whole frame, including child aliases.  VIEW is either
`network' or `matrix'.  WIDTH is the available number of columns."
  (let* ((matrix (eq view 'matrix))
         (silent (memq 'silence (lispm-tractatus-page-terms page)))
         (rows (lispm-tractatus--terminal-rows path edge-id facts matrix silent))
         (legend (delq nil
                       (list (concat (lispm-tractatus--terminal-mark t matrix) " "
                                     (lispm-tractatus-label "present" language))
                             (unless silent
                               (concat (lispm-tractatus--terminal-mark nil matrix) " "
                                       (lispm-tractatus-label "absent" language)))
                             (when (and matrix (not silent))
                               (concat "· " (lispm-tractatus-label "no-link" language)))
                             (when matrix
                               (lispm-tractatus-label "row-column" language))))))
    (concat (string-join
             (lispm-tractatus--terminal-lines
              (seq-mapcat (lambda (item)
                            (if (> (string-width item) width)
                                (split-string item)
                              (list item)))
                          legend)
              width)
             "\n")
            "\n"
            (if matrix
                (lispm-tractatus--terminal-matrix rows width (unless silent edge-id))
              (lispm-tractatus--terminal-network rows width)))))

(provide 'lispm-tractatus-terminal)
;;; lispm-tractatus-terminal.el ends here
