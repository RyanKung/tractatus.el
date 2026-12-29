;;; lispm-tractatus-drawing.el --- Draw and inspect the world -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1") (lispm-ui "0.14.5"))

;;; Commentary:

;; Both diagrams use the same paint function and hit targets.  A drawing
;; records locations in image pixels.  Each hotspot names a frame and a
;; real edge, vertex, or branch.  No screen coordinate enters the reading.

;;; Code:

(require 'dom)
(require 'lispm-ui-draw)
(require 'lispm-ui-tokens)
(require 'lispm-tractatus-reading)
(require 'lispm-tractatus-matrix)

(cl-defstruct (lispm-tractatus-drawing
               (:constructor lispm-tractatus--drawing)
               (:conc-name lispm-tractatus-d-))
  "One SVG and its editable TARGETS in LANGUAGE for a READING.
SIZE measures both axes.  PAINT supplies the shared edge styling.
COLORS is the theme palette.  CENTERS records selected stroke midpoints."
  svg size reading language paint colors targets centers)

(defun lispm-tractatus--colors ()
  "Choose the inks and paper that match the reader's light or dark page."
  (let* ((dark (lispm-ui-dark-p))
         (paper (if dark "#192328" "#f6f4ed"))
         (ink (if dark "#e2ebe9" "#22353e"))
         (core (if dark "#72d6cc" "#146e72"))
         (a (if dark "#f09b7b" "#b64b32"))
         (b (if dark "#85c2e5" "#22648a")))
    (list :paper paper :ink ink
          :ghost (lispm-ui-blend paper ink 0.15)
          :pale (lispm-ui-blend paper ink 0.33)
          :grey (lispm-ui-blend paper ink 0.44)
          :strong (lispm-ui-blend paper ink 0.70)
          :wire (lispm-ui-blend paper core 0.72)
          :wire-a (lispm-ui-blend paper a 0.76)
          :wire-b (lispm-ui-blend paper b 0.76)
          :core core :a a :b b
          :mark (if dark "#ffb261" "#c04721"))))

(defun lispm-tractatus--tone (path)
  "Identify the role of PATH in its immediate parent."
  (cond ((string-suffix-p "A" path) :a)
        ((string-suffix-p "B" path) :b)
        (t :core)))

(defun lispm-tractatus--path-id (path)
  "Abbreviate deep PATH labels without truncating the physical address."
  (cond ((string-empty-p path) "∅")
        ((> (length path) 14)
         (concat (substring path 0 3) "…" (substring path -7)))
        (t path)))

(defun lispm-tractatus--roles (reading)
  "Compute the page-specific edge roles for READING once per frame."
  (let* ((page (lispm-tractatus-current reading))
         (scene (lispm-tractatus-page-scene page))
         (terms (lispm-tractatus-page-terms page))
         (p (lispm-tractatus-r-basis reading))
         (q (lispm-tractatus--next-edge p))
         (focus (lispm-tractatus-edge-at (lispm-tractatus-selected reading)))
         (ends (list (lispm-tractatus-edge-a focus) (lispm-tractatus-edge-b focus)))
         (node (or (lispm-tractatus-r-node reading) (car ends)))
         (route (when (eq scene 'logic)
                  (lispm-tractatus--inputs (lispm-tractatus--operation page))))
         (atomic (member (lispm-tractatus-page-id page)
                         '("4.21" "4.22" "4.221" "4.23" "4.24" "4.25"))))
    (lambda (edge on)
      (let* ((id (lispm-tractatus-edge-id edge))
             (a (lispm-tractatus-edge-a edge))
             (b (lispm-tractatus-edge-b edge))
             (owner (lispm-tractatus-edge-owner edge))
             (suffix (lispm-tractatus-edge-suffix edge)))
        (cond
         ((memq 'silence terms) (if on :grey :hidden))
         ((and (or (lispm-tractatus-r-node reading) (memq 'object terms))
               (or (= a node) (= b node))) :core)
         ((and (memq scene '(language recursion))
               (memq owner (lispm-tractatus-strokes)))
          (lispm-tractatus--tone suffix))
         ((eq scene 'logic)
          (cond ((memq id route) :core)
                ((or (= id p) (= id q)) :a)
                ((and (memq 'all terms) (memq id (lispm-tractatus-wires))) :grey)
                (t :ghost)))
         ((eq scene 'picture)
          (cond ((or (= p id) (and (not atomic) (= q id))) :a)
                ((or (= 12 id) (and (not atomic) (= 31 id))) :core)
                ((memq 'context terms) :pale)
                (t :ghost)))
         ((and (memq 'path terms) (or (= id p) (= id q))) :core)
         ((and (memq 'near terms) (or (memq a ends) (memq b ends))) :core)
         ((and (memq 'gaps terms) (not on)) :a)
         ((and (memq 'layers terms) on)
          (aref [:core :a :b :strong] (lispm-tractatus-edge-layer edge)))
         ((and (memq 'facts terms) on) :core)
         ((or (memq scene '(local language recursion))
              (memq 'veil terms) (memq 'facts terms) (memq 'gaps terms)) :ghost)
         ((not on) :pale)
         ((memq owner (lispm-tractatus-strokes))
          (pcase suffix ("A" :wire-a) ("B" :wire-b) (_ :wire)))
         (t :grey))))))

(defun lispm-tractatus--painter (reading colors)
  "Make a function giving each edge of READING its ink from COLORS."
  (let* ((selection (lispm-tractatus-selection reading))
         (paired (lispm-tractatus-r-paired reading))
         (roles (lispm-tractatus--roles reading))
         (page (lispm-tractatus-current reading))
         (silent (memq 'silence (lispm-tractatus-page-terms page))))
    (lambda (path id)
      (let* ((edge (lispm-tractatus-edge-at id))
             (position (lispm-tractatus-address path id))
             (on (lispm-tractatus--on-p reading path id))
             (role (funcall roles edge on))
             (selected (and (not silent) (= (cdr selection) (cdr position))
                            (or (equal (car position) (car selection))
                                (and paired
                                     (equal (car position)
                                            (lispm-tractatus--other (car selection)))))))
             (priority (cond (selected 3)
                             ((memq role '(:core :a :b)) 2)
                             ((eq role :ghost) 0)
                             (t 1))))
        (list :color (plist-get colors (if selected :mark role))
              :on on :hidden (eq role :hidden) :selected selected
              :priority priority :role role)))))

(defun lispm-tractatus--target-help (drawing action)
  "Describe ACTION in DRAWING with the full physical address."
  (let ((lang (lispm-tractatus-d-language drawing))
        (reading (lispm-tractatus-d-reading drawing)))
    (pcase action
      (`(,(or 'edge 'counterpart) ,path ,id)
       (pcase-let ((`(,owner . ,stroke) (lispm-tractatus-address path id)))
         (format "%s   %s   %s@%d" (lispm-tractatus--edge-name id)
                 (lispm-tractatus-label
                  (if (lispm-tractatus--on-p reading path id) "present" "absent") lang)
                 owner stroke)))
      (`(node ,_ ,id)
       (let* ((v (lispm-tractatus-vertex-at id))
              (mask (lispm-tractatus-vertex-mask v)))
         (concat (lispm-tractatus-vertex-label v)
                 (when mask (concat "   " (lispm-tractatus-mask-name mask))))))
      (`(zoom ,path)
       (concat (lispm-tractatus-label "enter" lang) "  " path)))))

(defun lispm-tractatus--spot (drawing x y radius action)
  "Register ACTION at X and Y in DRAWING, with a pixel RADIUS."
  (push (list (cons 'circle (cons (cons (round x) (round y)) radius))
              'lispm-tractatus-spot
              (list 'pointer 'hand 'help-echo (lispm-tractatus--target-help drawing action)
                    'action action))
        (lispm-tractatus-d-targets drawing)))

(defun lispm-tractatus-hit (drawing x y)
  "Find the frontmost action in DRAWING at image coordinates X and Y."
  (let ((spot (lookup-image-map (lispm-tractatus-d-targets drawing)
                                (round x) (round y))))
    (plist-get (nth 2 spot) 'action)))

(defun lispm-tractatus--point (box id)
  "Place vertex ID in BOX, a vector of centre x, centre y and radius."
  (let ((v (lispm-tractatus-vertex-at id)))
    (cons (+ (aref box 0) (* (aref box 2) (lispm-tractatus-vertex-x v)))
          (+ (aref box 1) (* (aref box 2) (lispm-tractatus-vertex-y v))))))

(defun lispm-tractatus--child (box letter)
  "Apply the graph's similarity transform to BOX for LETTER."
  (let ((r (aref box 2)))
    (vector (+ (aref box 0) (* r (if (equal letter "A") -0.451 0.451)))
            (+ (aref box 1) (* r 0.251)) (* r 0.46))))

(defun lispm-tractatus--mid (a b)
  "Return the midpoint between pixel coordinates A and B."
  (cons (* 0.5 (+ (car a) (car b))) (* 0.5 (+ (cdr a) (cdr b)))))

(defun lispm-tractatus--offset (a b distance &optional normal)
  "From A, move DISTANCE towards B and NORMAL pixels to the left."
  (let* ((dx (- (car b) (car a))) (dy (- (cdr b) (cdr a)))
         (length (max 0.001 (sqrt (+ (* dx dx) (* dy dy)))))
         (nx (/ dx length)) (ny (/ dy length)))
    (cons (+ (car a) (* nx distance) (* (- ny) (or normal 0)))
          (+ (cdr a) (* ny distance) (* nx (or normal 0))))))

(defun lispm-tractatus--scale (box &optional suffix)
  "Scale details to BOX, reducing the two inlaid cores named by SUFFIX."
  (let ((scale (min 1.12 (sqrt (/ (aref box 2) 254.0)))))
    (if (string-empty-p (or suffix "")) scale (* scale 0.76))))

(defun lispm-tractatus--arrow (svg start control end style)
  "Trace a quadratic arrow on SVG from START via CONTROL to END in STYLE.
The head stops at the edge of the target.  A short link scales its head
and tail together, preventing the arrow from reversing at small sizes."
  (let* ((color (plist-get style :color))
         (level (plist-get style :priority))
         (scale (or (plist-get style :scale) 1.0))
         (weight (if (memq (plist-get style :role) '(:wire :wire-a :wire-b))
                     1.18 (aref [0.77 0.93 1.48 2.8] level)))
         (width (* weight (sqrt scale)))
         (room (sqrt (+ (expt (- (car start) (car end)) 2)
                        (expt (- (cdr start) (cdr end)) 2))))
         (gap (min (* room 0.29) (* scale (if (= level 3) 11.8 5.4))))
         (tip (lispm-tractatus--offset end control gap))
         (back (min (* room 0.24) (* scale (+ 3.7 (* weight 1.76)))))
         (wing (* 0.41 back))
         (base (lispm-tractatus--offset tip control (* 0.76 back)))
         (origin (lispm-tractatus--offset start control (* 0.85 gap)))
         (d (format "M %.2f %.2f Q %.2f %.2f %.2f %.2f"
                    (car origin) (cdr origin) (car control)
                    (cdr control) (car base) (cdr base))))
    (when (= level 3)
      (svg-node svg 'path :d d :fill "none" :stroke (plist-get style :paper)
                :stroke-width (+ width 3)))
    (svg-node svg 'path :d d :fill "none" :stroke color :stroke-width width
              :stroke-dasharray (if (plist-get style :on) "none"
                                  (if (= level 3) "6 3" "3 4")))
    (svg-polygon svg (list tip (lispm-tractatus--offset tip control back wing)
                           base (lispm-tractatus--offset tip control back (- wing)))
                 :fill color)))

(defun lispm-tractatus--stroke (drawing box path edge style)
  "Draw EDGE under STYLE in the frame PATH of BOX in DRAWING."
  (unless (plist-get style :hidden)
    (let* ((from (lispm-tractatus--point box (lispm-tractatus-edge-a edge)))
           (to (lispm-tractatus--point box (lispm-tractatus-edge-b edge)))
           (middle (lispm-tractatus--mid from to))
           (control (lispm-tractatus--offset
                     middle to 0 (* (aref box 2) (lispm-tractatus-edge-arc edge))))
           (center (lispm-tractatus--mid middle control))
           (id (lispm-tractatus-edge-id edge))
           (action (list 'edge path id))
           (paper (plist-get (lispm-tractatus-d-colors drawing) :paper))
           (scale (lispm-tractatus--scale box (lispm-tractatus-edge-suffix edge)))
           (svg (lispm-tractatus-d-svg drawing)))
      (lispm-tractatus--arrow svg from control to
                              (append (list :scale scale :paper paper) style))
      (let ((distance (max (abs (- (car from) (car to)))
                           (abs (- (cdr from) (cdr to))))))
        (cl-loop with steps = (min 25 (max 2 (ceiling distance 9)))
                 with help = (lispm-tractatus--target-help drawing action)
                 for i from 1 below steps for u = (/ (float i) steps)
                 for v = (- 1 u)
                 for x = (+ (* v v (car from)) (* 2 u v (car control)) (* u u (car to)))
                 for y = (+ (* v v (cdr from)) (* 2 u v (cdr control)) (* u u (cdr to)))
                 do (push (list (cons 'circle (cons (cons (round x) (round y)) 5))
                                'lispm-tractatus-spot
                                (list 'pointer 'hand 'help-echo help 'action action))
                          (lispm-tractatus-d-targets drawing))))
      (when (plist-get style :selected)
        (push (cons path center) (lispm-tractatus-d-centers drawing))))))

(defun lispm-tractatus--selection-marker (drawing box path)
  "Give the selected stroke in PATH of BOX the topmost hit target in DRAWING.
Several long arrows cross a miniature or pass through another vertex.
Draw their handles last so that a second click edits the selected link."
  (when-let* ((point (alist-get path (lispm-tractatus-d-centers drawing)
                                nil nil #'equal)))
    (let* ((reading (lispm-tractatus-d-reading drawing))
           (id (lispm-tractatus-selected reading))
           (edge (lispm-tractatus-edge-at id))
           (scale (lispm-tractatus--scale box (lispm-tractatus-edge-suffix edge)))
           (colors (lispm-tractatus-d-colors drawing))
           (ink (plist-get colors :mark))
           (paper (plist-get colors :paper))
           (on (lispm-tractatus--on-p reading path id)))
      (svg-circle (lispm-tractatus-d-svg drawing) (car point) (cdr point)
                  (* 5.4 scale) :fill (if on ink paper) :stroke (if on paper ink)
                  :stroke-width (* 1.5 scale))
      (lispm-tractatus--spot drawing (car point) (cdr point)
                             (max 3 (round (* 7 scale))) (list 'edge path id)))))

(defun lispm-tractatus--glyph (svg point radius color suffix)
  "Draw a node at POINT on SVG with RADIUS, COLOR and role SUFFIX."
  (let ((x (car point)) (y (cdr point)))
    (pcase suffix
      ("A" (svg-polygon svg (list (cons (- x radius) y) (cons x (- y radius))
                                  (cons (+ x radius) y) (cons x (+ y radius)))
                        :fill color))
      ("B" (svg-rectangle svg (- x radius) (- y radius) (* 2 radius) (* 2 radius)
                          :fill color))
      (_ (svg-circle svg x y radius :fill color)))))

(defun lispm-tractatus--label (svg point text color &optional size)
  "Typeset TEXT in COLOR on SVG at POINT using pixel SIZE."
  (lispm-ui-svg-label svg text (car point) (+ (cdr point) (* 0.34 (or size 13)))
                      color (list :size (or size 13) :weight "bold"
                                  :family "Helvetica Neue, DejaVu Sans, sans-serif")))

(defun lispm-tractatus--symbol (svg point text color size)
  "Set the mathematical symbol TEXT in COLOR at POINT in SVG at pixel SIZE."
  (lispm-ui-svg-label svg text (car point) (+ (cdr point) (* 0.28 size)) color
                      (list :size size :weight "normal" :style "italic"
                            :family "Georgia, DejaVu Serif, serif")))

(defun lispm-tractatus--vertex-ink (colors vertex scene active silent)
  "Find VERTEX ink among COLORS for SCENE, respecting ACTIVE and SILENT."
  (let ((mask (lispm-tractatus-vertex-mask vertex))
        (suffix (lispm-tractatus-vertex-suffix vertex)))
    (plist-get colors
               (cond (active :mark)
                     (silent :strong)
                     ((and mask (memq scene '(world language recursion logic)))
                      (lispm-tractatus--tone suffix))
                     ((memq scene '(world limit)) :ink)
                     (t :grey)))))

(defun lispm-tractatus--annotation (drawing vertex point text color)
  "Place TEXT in COLOR by VERTEX at POINT on DRAWING, clear of its arrows."
  (let* ((svg (lispm-tractatus-d-svg drawing))
         (id (lispm-tractatus-vertex-id vertex))
         (dx (pcase id ((or 0 6 7 13 14) -14) ((or 4 12) 14) (_ 0)))
         (dy (cond ((>= id 24) 16) ((zerop dx) -16) ((memq id '(0 4 6)) -7)
                   (t 0)))
         (x (min (- (lispm-tractatus-d-size drawing) 7) (max 7 (+ (car point) dx))))
         (y (+ (cdr point) dy))
         (width (max 13 (* (length text) 7.6))))
    (svg-rectangle svg (- x (* 0.5 width)) (- y 8) width 16
                   :rx 6 :fill (plist-get (lispm-tractatus-d-colors drawing) :paper))
    (lispm-tractatus--symbol svg (cons x y) text color (if (> width 13) 13 16))))

(defun lispm-tractatus--nodes (drawing box path)
  "Draw world points for frame PATH inside BOX of DRAWING."
  (let* ((svg (lispm-tractatus-d-svg drawing))
         (colors (lispm-tractatus-d-colors drawing))
         (reading (lispm-tractatus-d-reading drawing))
         (page (lispm-tractatus-current reading))
         (scene (lispm-tractatus-page-scene page))
         (silent (memq 'silence (lispm-tractatus-page-terms page)))
         (edge (lispm-tractatus-edge-at (lispm-tractatus-selected reading)))
         (large (> (aref box 2) 189)))
    (cl-loop for v across (lispm-tractatus-vertices)
             for id = (lispm-tractatus-vertex-id v)
             for suffix = (lispm-tractatus-vertex-suffix v)
             for point = (lispm-tractatus--point box id)
             for scale = (lispm-tractatus--scale box suffix)
             for mask = (lispm-tractatus-vertex-mask v)
             for end = (or (= id (lispm-tractatus-edge-a edge))
                           (= id (lispm-tractatus-edge-b edge)))
             for active = (and (not silent)
                               (or end (eql id (lispm-tractatus-r-node reading))))
             for known = (and (not silent) mask
                              (memq scene '(language recursion logic)))
             for color = (lispm-tractatus--vertex-ink colors v scene active silent)
             for label = (and (not silent) (string-empty-p suffix)
                              (or (and large (not mask))
                                  (and known large (memq mask '(12 10 8 15 0)))
                                  (and (eq scene 'picture) (memq id '(9 10 11)))))
             for text = (if (and known mask)
                            (lispm-tractatus-mask-name mask)
                          (lispm-tractatus-vertex-label v))
             do
             (if active
                 (progn
                   (svg-circle svg (car point) (cdr point) (* 11 scale)
                               :fill color :stroke (plist-get colors :paper)
                               :stroke-width 1.2)
                   (lispm-tractatus--symbol svg point (lispm-tractatus-vertex-label v)
                                            (plist-get colors :paper)
                                            (max 8 (* 16 scale))))
               (svg-circle svg (car point) (cdr point) (* 4.85 scale)
                           :fill (plist-get colors :paper))
               (lispm-tractatus--glyph svg point (* (if mask 3.65 4.35) scale)
                                       color suffix)
               (when label
                 (lispm-tractatus--annotation drawing v point text color)))
             (unless silent
               (lispm-tractatus--spot drawing (car point) (cdr point)
                                      (max 3 (round (* scale (if active 11 6))))
                                      (list 'node path id))))))

(defun lispm-tractatus--miniatures (drawing box path depth)
  "Draw smaller embedded cores to DEPTH at BOX and PATH in DRAWING."
  (when (> depth 0)
    (let ((svg (lispm-tractatus-d-svg drawing))
          (colors (lispm-tractatus-d-colors drawing))
          (reading (lispm-tractatus-d-reading drawing)))
      (dolist (letter '("A" "B"))
        (let* ((child (lispm-tractatus--child box letter))
               (owner (concat path letter))
               (color (plist-get colors (lispm-tractatus--tone letter))))
          (dolist (id (lispm-tractatus-wires))
            (let* ((edge (lispm-tractatus-edge-at id))
                   (a (lispm-tractatus--point child (lispm-tractatus-edge-a edge)))
                   (b (lispm-tractatus--point child (lispm-tractatus-edge-b edge))))
              (when (lispm-tractatus--on-p reading owner id)
                (svg-line svg (car a) (cdr a) (car b) (cdr b)
                          :stroke color :stroke-width 0.95 :opacity 0.68))))
          (lispm-tractatus--spot drawing (aref child 0) (- (aref child 1) (* 0.48 (aref child 2)))
                                 (* 0.53 (aref child 2)) (list 'zoom owner))
          (lispm-tractatus--miniatures drawing child owner (1- depth)))))))

(defun lispm-tractatus--mesh (drawing box terms)
  "Lay the mesh requested by TERMS across BOX in DRAWING."
  (let* ((svg (lispm-tractatus-d-svg drawing))
         (r (aref box 2)) (cx (aref box 0)) (cy (aref box 1))
         (color (plist-get (lispm-tractatus-d-colors drawing) :ghost)))
    (when (or (memq 'boundary terms) (memq 'space terms))
      (svg-circle svg cx cy r :stroke color :stroke-width 1.6 :fill "none"))
    (cond
     ((memq 'eye terms)
      (cl-loop for k from -6 to 6
               do (svg-line svg (- cx r) cy (+ cx (* r (cos (* 0.23 k))))
                            (+ cy (* r (sin (* 0.23 k)))) :stroke color)))
     ((or (memq 'triangles terms) (memq 'grid terms))
      (cl-loop for i from -7 to 7
               for u = (* i (/ r 8.0))
               for b = (sqrt (- (* r r) (* u u)))
               do (svg-line svg (- cx b) (+ cy u) (+ cx b) (+ cy u) :stroke color)
               (dolist (angle (if (memq 'triangles terms) '(1.047 -1.047) '(0)))
                 (svg-line svg (+ cx u) (- cy b) (+ cx u) (+ cy b)
                           :stroke color :transform
                           (format "rotate(%s %s %s)" (* angle (/ 180 float-pi)) cx cy))))))))

(defun lispm-tractatus--projection (drawing box)
  "Show the sign and its subject inside the same BOX in DRAWING."
  (let* ((reading (lispm-tractatus-d-reading drawing))
         (page (lispm-tractatus-current reading))
         (terms (lispm-tractatus-page-terms page))
         (svg (lispm-tractatus-d-svg drawing))
         (p (lispm-tractatus-r-basis reading))
         (q (lispm-tractatus--next-edge p))
         (u (lispm-tractatus-edge-at p))
         (v (lispm-tractatus-edge-at q)))
    (when (and (eq (lispm-tractatus-page-scene page) 'picture)
               (or (memq 'projection terms) (memq 'compare terms)))
      (cl-mapc
       (lambda (source target)
         (let ((a (lispm-tractatus--point box source))
               (b (lispm-tractatus--point box target)))
           (svg-line svg (car a) (cdr a) (car b) (cdr b) :stroke-dasharray "2 4"
                     :stroke-width 1.6
                     :stroke (plist-get (lispm-tractatus-d-colors drawing) :strong))))
       '(9 10 11) (list (lispm-tractatus-edge-a u) (lispm-tractatus-edge-b u)
                        (lispm-tractatus-edge-b v))))))

(defun lispm-tractatus--inlay (drawing child color)
  "Give the embedded network in CHILD a light wash of COLOR in DRAWING.
The ellipse spans its upper core and the smaller recurrences below it."
  (let ((svg (lispm-tractatus-d-svg drawing))
        (r (aref child 2)))
    (svg-ellipse svg (aref child 0) (- (aref child 1) (* r 0.16))
                 (* r 0.86) (* r 0.81)
                 :fill color :fill-opacity 0.055
                 :stroke color :stroke-opacity 0.27 :stroke-width 0.9)))

(defun lispm-tractatus--lens (drawing child owner color)
  "Write a zoom target for OWNER on the lower arc of CHILD in COLOR on DRAWING."
  (let* ((svg (lispm-tractatus-d-svg drawing))
         (x (aref child 0))
         (y (+ (aref child 1) (* 0.65 (aref child 2))))
         (scale (min 1 (sqrt (/ (aref child 2) 108.0))))
         (size (* scale 16))
         (arrow-x (+ x (* size 0.5)))
         (arrow-y (- y (* size 0.16)))
         (rise (* size 0.42))
         (tip-x (+ arrow-x rise))
         (tip-y (- arrow-y rise)))
    (svg-circle svg x y (* size 1.13)
                :fill (plist-get (lispm-tractatus-d-colors drawing) :paper))
    (lispm-tractatus--label svg (cons (- x (* size 0.22)) y)
                            (substring owner -1) color size)
    (svg-node svg 'path :fill "none" :stroke color :stroke-width (* 1.4 scale)
              :d (format "M %s %s L %s %s h %s M %s %s v %s"
                         arrow-x arrow-y tip-x tip-y (- rise) tip-x tip-y rise))
    (lispm-tractatus--spot drawing x y (round (* size 1.15)) (list 'zoom owner))))

(defun lispm-tractatus--world (drawing box path)
  "Paint the whole frame at PATH in BOX of DRAWING, in salience order."
  (let* ((reading (lispm-tractatus-d-reading drawing))
         (page (lispm-tractatus-current reading))
         (terms (lispm-tractatus-page-terms page))
         (colors (lispm-tractatus-d-colors drawing))
         (paint (lispm-tractatus-d-paint drawing))
         (groups (vector nil nil nil nil)))
    (lispm-tractatus--mesh drawing box terms)
    (unless (memq 'silence terms)
      (dolist (letter '("A" "B"))
        (lispm-tractatus--inlay drawing (lispm-tractatus--child box letter)
                                (plist-get colors (lispm-tractatus--tone letter)))))
    (cl-loop for edge across (lispm-tractatus-edges)
             for style = (funcall paint path (lispm-tractatus-edge-id edge))
             do (push (cons edge style) (aref groups (plist-get style :priority))))
    (cl-loop for group across groups do
             (dolist (item group)
               (lispm-tractatus--stroke drawing box path (car item) (cdr item))))
    (lispm-tractatus--projection drawing box)
    (lispm-tractatus--nodes drawing box path)
    (unless (memq 'silence terms)
      (dolist (letter '("A" "B"))
        (let* ((child (lispm-tractatus--child box letter))
               (owner (concat path letter))
               (color (plist-get colors (lispm-tractatus--tone letter))))
          (when (memq (lispm-tractatus-page-scene page) '(language recursion))
            (lispm-tractatus--miniatures drawing child owner
                                         (if (> (aref box 2) 200) 2 1)))
          (lispm-tractatus--lens drawing child owner color)))
      (lispm-tractatus--selection-marker drawing box path))))

(defun lispm-tractatus--branch-title (drawing point path title style)
  "Mark PATH in DRAWING with the clickable TITLE at POINT in STYLE."
  (let* ((svg (lispm-tractatus-d-svg drawing))
         (paper (plist-get (lispm-tractatus-d-colors drawing) :paper))
         (x (car point))
         (y (cdr point))
         (font (plist-get style :font))
         (height (* 1.2 font))
         (half (* font (+ 0.56 (* 0.35 (length title))))))
    (svg-rectangle svg (- x half) (- y (/ height 2)) (* 2 half) height
                   :fill paper :rx (/ height 2))
    (lispm-tractatus--label svg point title (plist-get style :color) font)
    (cl-loop for k from 0 to (floor half font) do
             (dolist (offset (if (= k 0) '(0) (list k (- k))))
               (lispm-tractatus--spot drawing (+ x (* font offset)) y
                                      (ceiling (* 0.61 font)) (list 'zoom path))))))

(defun lispm-tractatus--branch (drawing path x)
  "Nest the prefixes of PATH around a magnified frame at X in DRAWING."
  (let* ((svg (lispm-tractatus-d-svg drawing))
         (size (lispm-tractatus-d-size drawing))
         (side (substring path 0 1))
         (colors (lispm-tractatus-d-colors drawing))
         (color (plist-get colors (lispm-tractatus--tone side)))
         (radius (* 0.213 size))
         (cy (* 0.692 size))
         (depth (length path))
         (steps (min 7 depth))
         (pitch (min 20 (/ (* size 0.22) steps)))
         (paper (plist-get colors :paper)))
    (dotimes (i steps)
      (let* ((prefix (substring path 0 (if (= i 0) 1 (+ (- depth steps) i 1))))
             (final (= i (1- steps)))
             (layer (/ (float (- steps i)) steps))
             (span (* size (+ 0.214 (* 0.026 layer))))
             (top (- cy radius (* pitch (- steps i))))
             (height (+ (- cy top) span))
             (title (cond (final (lispm-tractatus--path-id path))
                          ((and (= i 1) (> depth steps)) "…")
                          (t (substring prefix -1))))
             (style (list :color color :font (min (if final 14 12) (* pitch 0.7)))))
        (svg-ellipse svg x (+ top (* height 0.5)) span (* height 0.5)
                     :stroke color :stroke-width (if final 1.2 0.85)
                     :stroke-opacity (if final 0.55 0.33) :fill paper)
        (lispm-tractatus--branch-title drawing (cons x top) prefix title style)))
    (lispm-tractatus--world drawing (vector x cy radius) path)))

(defun lispm-tractatus--comparison (drawing from to id)
  "Mark the correspondence FROM one stroke TO another for ID in DRAWING."
  (let* ((svg (lispm-tractatus-d-svg drawing))
         (reading (lispm-tractatus-d-reading drawing))
         (colors (lispm-tractatus-d-colors drawing))
         (equal-p (eq (lispm-tractatus--on-p reading (car from) id)
                      (lispm-tractatus--on-p reading (car to) id)))
         (color (plist-get colors (if equal-p :core :mark)))
         (middle (lispm-tractatus--mid (cdr from) (cdr to)))
         (size (lispm-tractatus-d-size drawing))
         (center (if (lispm-tractatus-r-paired reading)
                     (cons (* size 0.5) (cdr middle))
                   middle))
         (radius (min 10 (* size 0.019))))
    (lispm-tractatus--arrow svg (cdr from) center (cdr to)
                            (list :priority 2 :color color))
    (svg-circle svg (car center) (cdr center) radius :fill (plist-get colors :paper)
                :stroke color)
    (lispm-tractatus--label svg center (if equal-p "=" "≠") color (* 1.5 radius))))

(defun lispm-tractatus--pair (drawing path)
  "Keep both magnified copies at the suffix of PATH inside DRAWING."
  (let* ((size (lispm-tractatus-d-size drawing))
         (tail (substring path 1))
         (root (vector (* size 0.5) (* size 0.25) (* size 0.28)))
         (reading (lispm-tractatus-d-reading drawing))
         (colors (lispm-tractatus-d-colors drawing)))
    (dolist (id (lispm-tractatus-wires))
      (lispm-tractatus--stroke drawing root "" (lispm-tractatus-edge-at id)
                               (funcall (lispm-tractatus-d-paint drawing) "" id)))
    (cl-loop for v across (lispm-tractatus-vertices)
             when (and (lispm-tractatus-vertex-mask v)
                       (equal "" (lispm-tractatus-vertex-suffix v)))
             do (lispm-tractatus--glyph
                 (lispm-tractatus-d-svg drawing)
                 (lispm-tractatus--point root (lispm-tractatus-vertex-id v))
                 2.7 (plist-get colors :core) ""))
    (lispm-tractatus--branch drawing (concat "A" tail) (* size 0.25))
    (lispm-tractatus--branch drawing (concat "B" tail) (* size 0.75))
    (let ((centers (lispm-tractatus-d-centers drawing)))
      (when (and (length= centers 2)
                 (lispm-tractatus-present-p (lispm-tractatus-r-facts reading) "B" -1))
        (lispm-tractatus--comparison drawing (car centers) (cadr centers)
                                         (lispm-tractatus-selected reading))))))

(defun lispm-tractatus--correspond (drawing box path)
  "Trace a stroke from B to A to its subject in frame PATH of BOX in DRAWING."
  (let* ((reading (lispm-tractatus-d-reading drawing))
         (facts (lispm-tractatus-r-facts reading))
         (stroke (cdr (lispm-tractatus-selection reading)))
         (colors (lispm-tractatus-d-colors drawing))
         (svg (lispm-tractatus-d-svg drawing))
         (edge (lispm-tractatus-edge-at stroke))
         (prev nil))
    (when (memq stroke (lispm-tractatus-strokes))
      (dolist (suffix '("" "A" "B"))
        (let* ((inside (if (equal suffix "") box (lispm-tractatus--child box suffix)))
               (owner (concat path suffix))
               (a (lispm-tractatus--point inside (lispm-tractatus-edge-a edge)))
               (b (lispm-tractatus--point inside (lispm-tractatus-edge-b edge)))
               (point (lispm-tractatus--offset
                       (lispm-tractatus--mid a b) b 0
                       (* 0.5 (aref inside 2) (lispm-tractatus-edge-arc edge))))
               (color (plist-get colors (lispm-tractatus--tone suffix)))
               (on (lispm-tractatus-present-p facts owner stroke)))
          (when (and prev (lispm-tractatus-present-p facts owner -1))
            (lispm-tractatus--comparison drawing (cons owner point) prev stroke))
          (svg-circle svg (car point) (cdr point) 6.2
                      :fill (if on color (plist-get colors :paper))
                      :stroke (if on (plist-get colors :paper) color) :stroke-width 1.7)
          (lispm-tractatus--spot drawing (car point) (cdr point) 9
                                 (list 'counterpart owner stroke))
          (setq prev (cons owner point)))))))

(defun lispm-tractatus-draw (reading language size)
  "Compose READING in LANGUAGE into a SIZE pixel square with hit testing."
  (let* ((svg (svg-create size size))
         (path (lispm-tractatus-r-path reading))
         (id (lispm-tractatus-selected reading))
         (paired (and (lispm-tractatus-r-paired reading)
                      (not (memq 'silence (lispm-tractatus-page-terms
                                           (lispm-tractatus-current reading))))))
         (colors (lispm-tractatus--colors))
         (paint (lispm-tractatus--painter reading colors))
         (drawing (lispm-tractatus--drawing :svg svg :size size :colors colors
                                             :reading reading :language language
                                             :paint paint)))
    (lispm-ui-svg-fill svg 0 0 size size (plist-get colors :paper))
    (cond
     ((eq (lispm-tractatus-r-view reading) 'matrix)
      (lispm-tractatus-matrix
       svg size path id paired paint
       (apply-partially #'lispm-tractatus--spot drawing)
       (lambda (owner)
         (and (or paired (lispm-tractatus--recursive-p reading))
              (lispm-tractatus-present-p (lispm-tractatus-r-facts reading) owner -1)))
       colors))
     (paired (lispm-tractatus--pair drawing path))
     (t
      (let ((box (vector (* size 0.5) (* size 0.5) (* size 0.486))))
        (lispm-tractatus--world drawing box path)
        (when (lispm-tractatus--recursive-p reading)
          (lispm-tractatus--correspond drawing box path)))))
    drawing))

(provide 'lispm-tractatus-drawing)
;;; lispm-tractatus-drawing.el ends here
