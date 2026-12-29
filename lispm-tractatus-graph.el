;;; lispm-tractatus-graph.el --- World coordinates and stroke addresses -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; The companion graph.json contains one frame of the recursive world.
;; The reader loads this file once.  Every nested frame uses the same
;; coordinates, construction edges and canonical address rules.
;;
;; A visible edge belongs to PATH followed by its suffix, at the index
;; given by its owner.  For instance, visible edge 84 at path BA and
;; edge 31 at BAA both resolve to BAA@31.  Only the signs in the two
;; embedded cores change owners.  The arrows entering κ remain local.
;; The vectors, lists and records exposed here are shared read-only data.

;;; Code:

(require 'cl-lib)
(require 'json)

(cl-defstruct (lispm-tractatus-vertex
               (:constructor lispm-tractatus--vertex)
               (:copier nil))
  "One world point with stable ID and printable LABEL.
X and Y are measured in world radii.  MASK is a four-bit truth condition
or nil for a point outside the construction.  SUFFIX identifies the
local core (empty string) or a depicted core (A or B)."
  (id nil :type integer :read-only t)
  (label nil :type string :read-only t)
  (x nil :type float :read-only t)
  (y nil :type float :read-only t)
  (mask nil :type (or null (integer 0 15)) :read-only t)
  (suffix nil :type string :read-only t))

(cl-defstruct (lispm-tractatus-edge
               (:constructor lispm-tractatus--edge)
               (:copier nil))
  "Directed edge ID from vertex A to vertex B in LAYER.
ARC is the signed offset of the quadratic control point in world radii.
OWNER and SUFFIX give the canonical index and relative path of this
stroke.  INITIAL is its truth value before any edits."
  (id nil :type integer :read-only t)
  (a nil :type integer :read-only t)
  (b nil :type integer :read-only t)
  (layer nil :type integer :read-only t)
  (arc nil :type float :read-only t)
  (owner nil :type integer :read-only t)
  (suffix nil :type string :read-only t)
  (initial nil :type boolean :read-only t))

(defun lispm-tractatus--decode-vertex (id row)
  "Return the vertex at ID described by a compact JSON ROW."
  (cl-destructuring-bind (label x y mask suffix) row
    (lispm-tractatus--vertex :id id :label label :x (float x) :y (float y)
                             :mask mask :suffix suffix)))

(defun lispm-tractatus--decode-edge (id row)
  "Return the directed edge at ID described by a compact JSON ROW."
  (cl-destructuring-bind (a b layer arc owner suffix initial) row
    (lispm-tractatus--edge :id id :a a :b b :layer layer :arc (float arc)
                           :owner owner :suffix suffix :initial initial)))

(defun lispm-tractatus--decode-rows (rows decoder)
  "Convert ROWS to a vector by applying DECODER to each index and row."
  (vconcat (cl-loop for row in rows for id from 0
                    collect (funcall decoder id row))))

(defun lispm-tractatus--load-graph (file)
  "Read FILE and return its vertices, edges and construction metadata."
  (with-temp-buffer
    (let ((coding-system-for-read 'utf-8-unix))
      (insert-file-contents file))
    (let ((data (json-parse-buffer :object-type 'plist :array-type 'list
                                   :null-object nil :false-object nil)))
      (list :vertices (lispm-tractatus--decode-rows
                       (plist-get data :vertices) #'lispm-tractatus--decode-vertex)
            :edges (lispm-tractatus--decode-rows
                    (plist-get data :edges) #'lispm-tractatus--decode-edge)
            :strokes (plist-get data :strokes)
            :wires (plist-get data :wires)
            :masks (vconcat (plist-get data :masks))))))

(defconst lispm-tractatus--graph
  (lispm-tractatus--load-graph
   (expand-file-name "graph.json"
                     (file-name-directory (or load-file-name buffer-file-name))))
  "Shared world data loaded beside this module, independent of the reader.")

(defun lispm-tractatus-vertices ()
  "Return the shared vector of all visible vertices in one frame."
  (plist-get lispm-tractatus--graph :vertices))

(defun lispm-tractatus-edges ()
  "Return the shared vector of all visible edges in one frame."
  (plist-get lispm-tractatus--graph :edges))

(defun lispm-tractatus-vertex-at (id)
  "Return the vertex at zero-based index ID in the current frame."
  (aref (lispm-tractatus-vertices) id))

(defun lispm-tractatus-edge-at (id)
  "Return the visible edge at zero-based index ID in the current frame."
  (aref (lispm-tractatus-edges) id))

(defun lispm-tractatus-initial-p (id)
  "Return non-nil if the edge at ID is initially present."
  (lispm-tractatus-edge-initial (lispm-tractatus-edge-at id)))

(defun lispm-tractatus-strokes ()
  "Return the shared sorted list of local wire and junction edge IDs."
  (plist-get lispm-tractatus--graph :strokes))

(defun lispm-tractatus-wires ()
  "Return the shared list of local wire IDs in construction order."
  (plist-get lispm-tractatus--graph :wires))

(defun lispm-tractatus-mask-name (mask)
  "Return the formula for MASK in FF, FT, TF, TT bit order."
  (aref (plist-get lispm-tractatus--graph :masks) mask))

(provide 'lispm-tractatus-graph)
;;; lispm-tractatus-graph.el ends here
