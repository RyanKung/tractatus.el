;;; lispm-tractatus-matrix.el --- Recursive incidence matrix -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1") (lispm-ui "0.14.5"))

;;; Commentary:

;; The same ordered intervals label both axes.  A cell takes its row
;; from the source and its column from the destination, even for arrows
;; between distinct blocks.  An alias in a child interval is already a
;; visible edge of the parent, so it must not be painted a second time.
;; The two magnified branches retain disjoint intervals on one diagonal.
;; Only the supplied callbacks read or change application state.

;;; Code:

(require 'cl-lib)
(require 'subr-x)
(require 'svg)
(require 'lispm-ui-draw)
(require 'lispm-ui-tokens)
(require 'lispm-tractatus-graph)

(cl-defstruct (lispm-tractatus--matrix
               (:constructor lispm-tractatus--matrix-new)
               (:conc-name lispm-tractatus--m-))
  "One render pass on SVG, between axis ORIGIN and END.
PAPER and INK are theme colors.  TONES holds the core and branch inks.
SELECTED is a visible edge index.  PAINT, HIT and PROJECTED are callbacks."
  svg origin end paper ink tones selected paint hit projected)

(cl-defstruct (lispm-tractatus--block
               (:constructor lispm-tractatus--block-new)
               (:conc-name lispm-tractatus--b-))
  "One diagonal interval at PATH, from LEFT over SPAN pixels.
PITCH is the local cell size.  Each member of CHILDREN is another block.
TONE identifies the branch containing this part of the diagonal."
  path left span pitch children tone)

(defconst lispm-tractatus--matrix-order
  (let* ((vertices (append (lispm-tractatus-vertices) nil))
         (local (cl-remove-if-not
                 (lambda (v) (equal "" (lispm-tractatus-vertex-suffix v)))
                 vertices))
         (masks (cl-loop for v in vertices
                         when (equal "A" (lispm-tractatus-vertex-suffix v))
                         collect (lispm-tractatus-vertex-mask v)))
         (core (append (mapcar (lambda (mask)
                                 (cl-find mask local :key #'lispm-tractatus-vertex-mask))
                               masks)
                       (list (cl-find "κ" local :key #'lispm-tractatus-vertex-label
                                      :test #'equal)))))
    (vconcat (mapcar #'lispm-tractatus-vertex-id
                     (append core (cl-set-difference local core)))))
  "Local IDs in construction order, then κ and the remaining points.")

(defconst lispm-tractatus--matrix-slots
  (cl-map 'vector
          (lambda (vertex)
            (let ((suffix (lispm-tractatus-vertex-suffix vertex))
                  (mask (lispm-tractatus-vertex-mask vertex)))
              (if (equal suffix "")
                  (cl-position (lispm-tractatus-vertex-id vertex)
                               lispm-tractatus--matrix-order)
                (cl-position mask lispm-tractatus--matrix-order
                             :key (lambda (id)
                                    (lispm-tractatus-vertex-mask
                                     (lispm-tractatus-vertex-at id)))))))
          (lispm-tractatus-vertices))
  "Local row or column of each vertex, including both copies of the core.")

(defun lispm-tractatus--matrix-block (frame path left span shares)
  "Allocate the block at PATH on FRAME with LEFT, SPAN and local SHARES.
Each fraction reserves local space before dividing the rest equally."
  (let* ((side (* span (or (car shares) 1.0)))
         (child (/ (- span side) 2.0))
         (tones (lispm-tractatus--m-tones frame))
         (slots (if shares (length lispm-tractatus--matrix-order) 16)))
    (lispm-tractatus--block-new
     :path path :left left :span span
     :tone (pcase (and (> (length path) 0) (aref path (1- (length path))))
             (?A (cadr tones)) (?B (caddr tones)) (_ (car tones)))
     :pitch (/ side slots)
     :children (when shares
                 (cl-loop for tag in '("A" "B") for i from 0
                          collect (lispm-tractatus--matrix-block
                                   frame (concat path tag) (+ left side (* i child))
                                   child (cdr shares)))))))

(defun lispm-tractatus--matrix-band (block id)
  "Return the center and pitch of vertex ID within BLOCK."
  (let* ((suffix (lispm-tractatus-vertex-suffix (lispm-tractatus-vertex-at id)))
         (part (pcase suffix
                 ("A" (car (lispm-tractatus--b-children block)))
                 ("B" (cadr (lispm-tractatus--b-children block)))
                 (_ block)))
         (pitch (lispm-tractatus--b-pitch part)))
    (cons (+ (lispm-tractatus--b-left part)
             (* pitch (+ 0.5 (aref lispm-tractatus--matrix-slots id))))
          pitch)))

(defun lispm-tractatus--matrix-grid (frame block)
  "Draw BLOCK and its core grid in FRAME, with true gaps between data cells."
  (let* ((svg (lispm-tractatus--m-svg frame))
         (p (lispm-tractatus--b-left block))
         (span (lispm-tractatus--b-span block))
         (pitch (lispm-tractatus--b-pitch block))
         (tone (lispm-tractatus--b-tone block))
         (slots (if (lispm-tractatus--b-children block)
                    (length lispm-tractatus--matrix-order) 16))
         (side (* slots pitch))
         (core (* pitch 16)))
    (svg-rectangle svg p p span span :stroke tone :stroke-opacity 0.56
                   :fill tone :fill-opacity 0.022 :stroke-width 0.9)
    (svg-rectangle svg p p core core :fill tone :fill-opacity 0.075)
    (when (> pitch 2.4)
      (let ((lines
             (cl-loop for i from 1 below slots
                      for at = (+ p (* i pitch))
                      collect (format "M%.2f %.2fh%.2fM%.2f %.2fv%.2f"
                                      p at span at p span))))
        (svg-node svg 'path :d (string-join lines) :stroke tone
                  :stroke-width 0.55 :stroke-opacity 0.22 :fill "none")))
    (when (lispm-tractatus--b-children block)
      (dolist (pos (list (+ p core) (+ p side) (+ p (/ (+ span side) 2.0))))
        (svg-line svg p pos (+ p span) pos :stroke tone :stroke-opacity 0.34)
        (svg-line svg pos p pos (+ p span) :stroke tone :stroke-opacity 0.34)))
    (dolist (child (lispm-tractatus--b-children block))
      (lispm-tractatus--matrix-grid frame child))))

(defun lispm-tractatus--matrix-pin-neighbor-p (point pin)
  "Return non-nil when the axis mark at POINT would crowd selection PIN."
  (and pin
       (if (< (car point) (cdr point))
           (< (abs (- (cdr point) (cdr pin))) 10.5)
         (< (abs (- (car point) (car pin))) 10.5))))

(defun lispm-tractatus--matrix-label (frame text pos rail style &optional action)
  "Put TEXT at POS on both axes of FRAME at RAIL, with STYLE and ACTION."
  (pcase-let* ((`(,tone ,size ,weight . ,extra) style)
               (node (eq (car action) 'node))
               (font (if node
                         (list :family "Georgia, DejaVu Serif, serif"
                               :style "italic" :size size :weight weight)
                       (list :family "Helvetica Neue, DejaVu Sans, sans-serif"
                             :size size :weight weight))))
    (dolist (point (list (cons pos rail) (cons rail pos)))
      (unless (lispm-tractatus--matrix-pin-neighbor-p point (car extra))
        (lispm-ui-svg-label (lispm-tractatus--m-svg frame) text
                            (car point) (+ (cdr point) (* 0.31 size)) tone font))
      (when action
        (funcall (lispm-tractatus--m-hit frame) (car point) (cdr point)
                 (* size 0.69) action)))))

(defun lispm-tractatus--matrix-pin (frame block)
  "Find the horizontal and vertical pin locations for BLOCK on FRAME."
  (when-let* ((id (lispm-tractatus--m-selected frame))
              (edge (lispm-tractatus-edge-at id))
              (paint (lispm-tractatus--m-paint frame))
              (style (funcall paint (lispm-tractatus--b-path block) id))
              ((not (plist-get style :hidden)))
              ((or (not (plist-member style :selected)) (plist-get style :selected))))
    (cons (car (lispm-tractatus--matrix-band block (lispm-tractatus-edge-b edge)))
          (car (lispm-tractatus--matrix-band block (lispm-tractatus-edge-a edge))))))

(defun lispm-tractatus--matrix-axes (frame block paired)
  "Label local objects and child paths in BLOCK on FRAME.
Use a second rail for local names when PAIRED."
  (let* ((start (lispm-tractatus--b-left block))
         (pitch (lispm-tractatus--b-pitch block))
         (origin (lispm-tractatus--m-origin frame))
         (rail (if paired (- origin 10) (* origin 0.46)))
         (stride (ceiling (/ 9.0 pitch)))
         (pin (lispm-tractatus--matrix-pin frame block))
         (font (list (lispm-tractatus--m-ink frame)
                     (min 14 (max 10 pitch)) "normal" pin)))
    (cl-loop for id across lispm-tractatus--matrix-order for i from 0
             when (zerop (mod i stride)) do
             (lispm-tractatus--matrix-label
              frame (lispm-tractatus-vertex-label (lispm-tractatus-vertex-at id))
              (+ start (* pitch (+ 0.5 i))) rail font
              (list 'node (lispm-tractatus--b-path block) id)))
    (dolist (child (lispm-tractatus--b-children block))
      (let* ((path (lispm-tractatus--b-path child))
             (left (lispm-tractatus--b-left child))
             (span (lispm-tractatus--b-span child))
             (tone (lispm-tractatus--b-tone child))
             (svg (lispm-tractatus--m-svg frame))
             (rule (- origin 2))
             (child-rail (if paired (- origin 24) rail))
             (more (and (not paired) (> span 113))))
        (svg-line svg (+ left 2) rule (+ left span -2) rule :stroke tone)
        (svg-line svg rule (+ left 2) rule (+ left span -2) :stroke tone)
        ;; Register the background first, so concrete edges drawn on top
        ;; remain individually editable even in a small child interval.
        (let ((mid (+ left (* 0.5 span))))
          (funcall (lispm-tractatus--m-hit frame) mid mid (* span 0.48)
                   (list 'zoom path)))
        (lispm-tractatus--matrix-label
         frame (substring path -1) (+ left (* span (if more 0.33 0.5)))
         child-rail (list tone 14 "bold") (list 'zoom path))
        (when more
          (dolist (part (lispm-tractatus--b-children child))
            (let ((target (lispm-tractatus--b-path part)))
              (lispm-tractatus--matrix-label
               frame (substring target -2)
               (+ (lispm-tractatus--b-left part) (* 0.5 (lispm-tractatus--b-span part)))
               rail (list tone 10 "bold") (list 'zoom target)))))))))

(defun lispm-tractatus--matrix-projection (frame letter sign object)
  "Mark projected points of SIGN on OBJECT in FRAME if LETTER is active."
  (when-let* ((projected (lispm-tractatus--m-projected frame))
              ((funcall projected letter)))
    (let* ((svg (lispm-tractatus--m-svg frame))
           (column (lispm-tractatus--b-pitch object))
           (row (lispm-tractatus--b-pitch sign))
           (r (min 3.5 (* 0.62 (min column row))))
           (tone (lispm-tractatus--b-tone sign)))
      (dotimes (slot 16)
        (let ((x (+ (lispm-tractatus--b-left object) (* (+ 0.5 slot) column)))
              (y (+ (lispm-tractatus--b-left sign) (* (+ 0.5 slot) row))))
          (svg-polygon svg (list (cons x (- y r)) (cons (+ x r) y)
                                 (cons x (+ y r)) (cons (- x r) y))
                       :fill tone :fill-opacity 0.62))))))

(defun lispm-tractatus--matrix-cell (frame block edge style)
  "Draw one EDGE in BLOCK from STYLE and register its action on FRAME."
  (let* ((column (lispm-tractatus--matrix-band block (lispm-tractatus-edge-b edge)))
         (row (lispm-tractatus--matrix-band block (lispm-tractatus-edge-a edge)))
         (x (car column)) (y (car row))
         (pitch (min (cdr row) (cdr column)))
         (id (lispm-tractatus-edge-id edge))
         (path (lispm-tractatus--b-path block))
         (color (plist-get style :color))
         (on (plist-get style :on))
         (strong (> (or (plist-get style :priority) 0) 1))
         (width (max 0.65 (* pitch (if strong 0.83 0.69))))
         (left (- x (* 0.5 width))) (top (- y (* 0.5 width)))
         (svg (lispm-tractatus--m-svg frame)))
    (if on
        (lispm-ui-svg-fill svg left top width width color)
      (svg-rectangle svg left top width width :stroke color
                     :stroke-width (min 1.5 (* width 0.22))
                     :fill (lispm-tractatus--m-paper frame)))
    (funcall (lispm-tractatus--m-hit frame) x y (max 0.6 (* 0.49 pitch))
             (list 'edge path id))
    (when (if (plist-member style :selected)
              (plist-get style :selected)
            (eql id (lispm-tractatus--m-selected frame)))
      (list x y pitch color on edge))))

(defun lispm-tractatus--matrix-facts (frame block &optional nested)
  "Paint FRAME facts once in BLOCK and return its selected cell.
For NESTED blocks omit local construction wires already drawn as aliases."
  (let ((path (lispm-tractatus--b-path block)) selection)
    (cl-loop for edge across (lispm-tractatus-edges)
             for id = (lispm-tractatus-edge-id edge)
             unless (and nested (memq id (lispm-tractatus-wires))) do
             (let ((style (funcall (lispm-tractatus--m-paint frame) path id)))
               (unless (plist-get style :hidden)
                 (let ((mark (lispm-tractatus--matrix-cell frame block edge style)))
                   (when (and mark (not nested)) (setq selection mark))))))
    (unless nested
      (dolist (child (lispm-tractatus--b-children block))
        (when (lispm-tractatus--b-children child)
          (lispm-tractatus--matrix-facts frame child t))))
    selection))

(defun lispm-tractatus--matrix-highlight (frame mark)
  "Trace the row and column of MARK to both axes of FRAME."
  (pcase-let* ((`(,x ,y ,pitch ,tone ,_on ,edge) mark)
               (svg (lispm-tractatus--m-svg frame))
               (p (lispm-tractatus--m-origin frame))
               (rail (if (> p 30) (- p 10) (* p 0.46)))
               (r (max 3 (* 0.59 pitch)))
               (guide (format "M%.2f %.2fH%.2fM%.2f %.2fV%.2f"
                              p y (- x r) x p (- y r))))
    (svg-node svg 'path :d guide
              :stroke tone :stroke-width (max 2 pitch)
              :stroke-opacity 0.12 :fill "none")
    (svg-node svg 'path :d guide
              :stroke tone :stroke-width 0.8 :stroke-opacity 0.76
              :stroke-dasharray "2 3" :fill "none")
    ;; Sparse axes can omit either end of this particular arrow.  Pin
    ;; both names to their own bands even when marks are subpixel-sized.
    (cl-mapc
     (lambda (id cx cy)
       (svg-circle svg cx cy 7.6 :fill tone)
       (lispm-ui-svg-label
        svg (lispm-tractatus-vertex-label (lispm-tractatus-vertex-at id))
        cx (+ cy 3.6) (lispm-tractatus--m-paper frame)
        '(:family "Georgia, DejaVu Serif, serif" :size 12 :weight "normal"
                  :style "italic")))
     (list (lispm-tractatus-edge-a edge) (lispm-tractatus-edge-b edge))
     (list rail x) (list y rail))
    (svg-rectangle svg (- x r) (- y r) (* 2 r) (* 2 r)
                   :fill "none" :stroke tone :stroke-width 1.5 :rx 1.5)))

(defun lispm-tractatus--matrix-compare (frame a b)
  "Draw the B to A comparison of two selected cells on FRAME.
The equality symbol compares only these two occurrences."
  (pcase-let* ((`(,x ,y ,pitch ,_ ,a-on ,_) a)
               (`(,u ,v ,_ ,_ ,b-on ,_) b)
               (svg (lispm-tractatus--m-svg frame))
               (ink (caddr (lispm-tractatus--m-tones frame)))
               (paper (lispm-tractatus--m-paper frame))
               (offset (+ 6 (* 0.5 pitch)))
               (mx (+ x (* 0.75 (- u x)) (* offset 0.25)))
               (my (+ y (* 0.25 (- v y)) (* offset -0.25)))
               (d (format "M%.2f %.2fQ%.2f %.2f %.2f %.2f"
                          u (- v offset) u y (+ x offset) y)))
    (svg-node svg 'path :d d :fill "none" :stroke paper :stroke-width 4)
    (svg-node svg 'path :d d :fill "none" :stroke ink
              :stroke-width 1.35 :stroke-dasharray "4 3")
    (svg-polygon svg (list (cons (+ x offset -3) y)
                           (cons (+ x offset 4) (- y 3))
                           (cons (+ x offset 4) (+ y 3))) :fill ink)
    (svg-circle svg mx my 10 :fill paper :stroke ink)
    (lispm-ui-svg-label svg (if (eq a-on b-on) "=" "≠") mx (+ my 5) ink
                        '(:family "Helvetica, sans-serif" :size 16 :weight "bold"))))

(defun lispm-tractatus--matrix-levels (path span)
  "Return the depths of PATH visible across SPAN, with nil for a fold."
  (let ((depth (length path))
        (limit (max 4 (min 9 (floor span 13)))))
    (if (<= depth limit)
        (number-sequence 1 depth)
      (append '(1 2 nil) (number-sequence (+ (- depth limit) 4) depth)))))

(defun lispm-tractatus--matrix-branch (frame path left span)
  "Retain nested intervals down to PATH in a FRAME range from LEFT over SPAN."
  (let* ((svg (lispm-tractatus--m-svg frame))
         (tones (lispm-tractatus--m-tones frame))
         (tone (if (eql (aref path 0) ?A) (cadr tones) (caddr tones)))
         (levels (lispm-tractatus--matrix-levels path span))
         (n (length levels))
         (pitch (min 19 (/ (- span 3) n)))
         (center (+ left (* 0.5 span)))
         (step (min 7 (/ (* span 0.22) n)))
         (origin (lispm-tractatus--m-origin frame))
         (rail (- origin 34))
         (lo left) (width span))
    (cl-loop for depth in levels for i from 0
             for pos = (+ center (* pitch (- i (* 0.5 (1- n)))))
             for y = (+ 20 (* (- rail 20) (/ (float i) n))) do
             (lispm-tractatus--matrix-label
              frame (if depth (substring path (1- depth) depth) "…")
              pos 10 (list tone (min 14 pitch) "bold")
              (when depth (list 'zoom (substring path 0 depth))))
             (when depth
               (svg-rectangle svg lo lo width width :stroke tone
                              :stroke-width 1 :stroke-opacity 0.39 :fill "none")
               (svg-line svg lo y (+ lo width) y :stroke tone :stroke-opacity 0.32
                         :stroke-width 0.74)
               (svg-line svg y lo y (+ lo width) :stroke tone :stroke-opacity 0.32
                         :stroke-width 0.74)
               (when (< depth (length path))
                 ;; Before A comes only the compressed local band.  Before
                 ;; B come both the local band and the unexpanded A branch.
                 (setq lo (+ lo (* step (if (eql ?A (aref path depth)) 0.52 1)))
                       width (- width step)))))
    (let* (;; Even on narrow frames give each child at least 16 pixels,
           ;; one per truth condition, where the available width permits.
           (share (max 0.47 (min 0.64 (- 1.0 (/ 32.8 width)))))
           (block (lispm-tractatus--matrix-block frame path lo width (list share))))
      (setf (lispm-tractatus--b-tone block) tone)
      block)))

(defun lispm-tractatus--matrix-focus (frame block paired)
  "Draw a focused BLOCK on FRAME and return its marked cell.
When PAIRED, show object axes beneath the path labels."
  (lispm-tractatus--matrix-grid frame block)
  (lispm-tractatus--matrix-axes frame block paired)
  (pcase-let ((`(,a ,b) (lispm-tractatus--b-children block)))
    (lispm-tractatus--matrix-projection frame (lispm-tractatus--b-path a) a block)
    (lispm-tractatus--matrix-projection frame (lispm-tractatus--b-path b) b a))
  (when-let* ((mark (lispm-tractatus--matrix-facts frame block)))
    (lispm-tractatus--matrix-highlight frame mark)
    mark))

(defun lispm-tractatus--matrix-paired (frame path)
  "Fit two copies of the suffix of PATH inside a single diagonal on FRAME."
  (let* ((origin (lispm-tractatus--m-origin frame))
         (side (- (lispm-tractatus--m-end frame) origin))
         (root-span (max 16.0 (* 0.08 side)))
         (span (* 0.5 (- side root-span)))
         (left (+ origin root-span))
         (tail (substring path 1))
         (a (lispm-tractatus--matrix-branch frame (concat "A" tail) left span))
         (b (lispm-tractatus--matrix-branch frame (concat "B" tail)
                                           (+ left span) span))
         (root (lispm-tractatus--matrix-block frame "" origin (- left origin) nil)))
    (svg-rectangle (lispm-tractatus--m-svg frame) origin origin side side
                   :fill "none" :stroke (lispm-tractatus--m-ink frame)
                   :stroke-opacity 0.32)
    (lispm-tractatus--matrix-grid frame root)
    (dolist (id (lispm-tractatus-wires))
      (let ((style (funcall (lispm-tractatus--m-paint frame) "" id)))
        (unless (plist-get style :hidden)
          (lispm-tractatus--matrix-cell frame root (lispm-tractatus-edge-at id)
                                        style))))
    (lispm-tractatus--matrix-projection frame "B" b a)
    (let ((first (lispm-tractatus--matrix-focus frame a t))
          (second (lispm-tractatus--matrix-focus frame b t)))
      (when (and first second
                 (or (not (lispm-tractatus--m-projected frame))
                     (funcall (lispm-tractatus--m-projected frame) "B")))
        (lispm-tractatus--matrix-compare frame first second)))))

(defun lispm-tractatus-matrix (svg size path selected paired paint hit
                                  &optional projected-p colors)
  "Draw a SIZE by SIZE matrix in SVG for PATH and SELECTED visible edge.
When PAIRED, magnify both outer branches at the suffix of PATH.
Call PAINT with a frame path and edge ID for its style.  Call HIT with
a pixel center X, Y, a positive radius and a reader action.  When
PROJECTED-P accepts a child path, draw that projection as diamonds.
COLORS supplies the reader's paper, ink, core and two branch colors."
  (let* ((origin (if paired 62 (if (< size 420) 23 28)))
         (end (- size 5.0))
         (paper (or (plist-get colors :paper) (lispm-ui-token :surface-0) "#ffffff"))
         (ink (or (plist-get colors :ink) (lispm-ui-token :text) "#202529"))
         (tones (cond (colors
                       (mapcar (lambda (role) (plist-get colors role)) '(:core :a :b)))
                      ((< (lispm-ui-relative-luminance paper) 0.2)
                       '("#66d4cd" "#ff9c76" "#8cbcff"))
                      (t '("#0b7776" "#c35536" "#376bb2"))))
         (frame (lispm-tractatus--matrix-new
                 :svg svg :origin origin :end end :ink ink :paper paper :tones tones
                 :selected selected :paint paint :hit hit :projected projected-p)))
    (lispm-ui-svg-fill svg 0 0 size size paper)
    (if (and paired (> (length path) 0))
        (lispm-tractatus--matrix-paired frame path)
      (let ((block (lispm-tractatus--matrix-block frame path origin (- end origin)
                                                 '(0.56 0.64))))
        (setf (lispm-tractatus--b-tone block) (car tones))
        (lispm-tractatus--matrix-focus frame block nil)))
    svg))

(provide 'lispm-tractatus-matrix)
;;; lispm-tractatus-matrix.el ends here
