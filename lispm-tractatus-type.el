;;; lispm-tractatus-type.el --- Typography of the illustrated edition -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Package-Requires: ((emacs "30.1") (lispm-ui "0.14.5"))

;;; Commentary:

;; The book has a paper ground, with mathematical signs in the same
;; inks as the figure.  All changes to Emacs faces stay in this buffer.
;; The small diagrams in the running head are vector signs, the book
;; text stays selectable, searchable and readable without SVG.

;;; Code:

(require 'face-remap)
(require 'lispm-ui-layout)
(require 'lispm-ui-figure nil t)
(require 'lispm-tractatus-drawing)

(declare-function lispm-ui-figure "lispm-ui-figure" (image lines &rest options))

(defvar-local lispm-tractatus--inks nil
  "Palette used by the illustrated edition, nil on a text terminal.")

(defvar-local lispm-tractatus--families nil
  "Font choices local to this reader's display.")

(defvar-local lispm-tractatus--remaps nil
  "Face remapping cookies for this buffer's reading surface.")

(defun lispm-tractatus--ink (name)
  "Return the color of ink NAME for the current page."
  (plist-get lispm-tractatus--inks name))

(defun lispm-tractatus--reset-paper ()
  "Release the illustrated page's face overrides before text rendering."
  (mapc #'face-remap-remove-relative lispm-tractatus--remaps)
  (setq lispm-tractatus--remaps nil
        lispm-tractatus--inks nil
        lispm-tractatus--families nil))

(defun lispm-tractatus--paper ()
  "Match the reading surface to the drawing without changing the host."
  (unless lispm-tractatus--families
    (let ((fonts (font-family-list)))
      (setq lispm-tractatus--families
            (mapcar
             (lambda (entry)
               (cons (car entry) (seq-find (lambda (family) (member family fonts))
                                           (cdr entry))))
             '((roman "Baskerville" "Georgia" "Libertinus Serif" "DejaVu Serif")
               (sans "Helvetica Neue" "Helvetica" "Arial" "DejaVu Sans")
               (mono "Menlo" "Consolas" "DejaVu Sans Mono")
               (zh "Songti SC" "Noto Serif CJK SC" "PingFang SC"
                   "Microsoft YaHei" "SimSun")
               (ja "Hiragino Mincho ProN" "Noto Serif CJK JP" "Hiragino Sans"
                   "Yu Mincho" "Yu Gothic" "Meiryo"))))))
  (let ((inks (lispm-tractatus--colors)))
    (unless (equal inks lispm-tractatus--inks)
      (mapc #'face-remap-remove-relative lispm-tractatus--remaps)
      (setq lispm-tractatus--inks inks
            lispm-tractatus--remaps
            (mapcar (lambda (face)
                      (face-remap-add-relative
                       face :foreground (lispm-tractatus--ink :ink)
                       :background (lispm-tractatus--ink :paper)
                       :box nil :underline nil :overline nil
                       :weight 'normal))
                    '(default header-line header-line-inactive fringe))))))

(defun lispm-tractatus--face (style &optional color height weight italic)
  "Return face attributes for STYLE, COLOR, HEIGHT, WEIGHT and ITALIC.
HEIGHT is an integer number of points."
  (let ((family (alist-get style lispm-tractatus--families)))
    (append (when family (list :family family))
            (list :foreground (lispm-tractatus--ink (or color :ink))
                  :weight (or weight 'normal) :height (* 10 (or height 14))
                  :slant (if italic 'italic 'normal) :underline nil))))

(defun lispm-tractatus--print (string style &optional color height weight italic)
  "Typeset STRING in STYLE with optional COLOR, HEIGHT, WEIGHT and ITALIC."
  (if lispm-tractatus--inks
      (propertize string 'face (lispm-tractatus--face style color height weight italic))
    string))

(defun lispm-tractatus--gap (pixels)
  "Leave PIXELS of horizontal whitespace or one text column."
  (if lispm-tractatus--inks (lispm-ui-text-space pixels) " "))

(defun lispm-tractatus--mark (kind &optional color)
  "Draw the symbol KIND in COLOR in the running head or view selector."
  (let* ((ink (lispm-tractatus--ink (or color :ink)))
         (pager (memq kind '(next previous)))
         (width (cond (pager 46) ((eq kind 'book) 34) (t 20)))
         (height (if pager 48 width))
         (svg (svg-create width height)))
    (pcase kind
      ('book
       (svg-node svg 'path :d "M2 29L16 4L30 29ZM9 16.5H23L16 29Z"
                 :fill "none" :stroke ink :stroke-width 1.45)
       (dolist (pt '((2 29) (16 4) (30 29) (9 16.5) (23 16.5) (16 29)))
         (svg-circle svg (car pt) (cadr pt) 2 :fill ink)))
      ((or 'next 'previous)
       (svg-node svg 'path
                 :d (if (eq kind 'next)
                        "M12 24H34M26 16L34 24L26 32"
                      "M34 24H12M20 16L12 24L20 32")
                 :fill "none" :stroke ink :stroke-width 1.8
                 :stroke-linecap "round" :stroke-linejoin "round"))
      ('matrix
       (dotimes (x 3)
         (dotimes (y 3)
           (svg-rectangle svg (+ 2 (* x 6)) (+ 2 (* y 6)) 4 4
                          :fill ink :fill-opacity (if (= x y) 1.0 0.56)))))
      ('network
       (svg-node svg 'path :d "M3 13L9 3L17 15ZM3 13L12 10L9 3M12 10L17 15"
                 :fill "none" :stroke ink :stroke-width 1.2)
       (dolist (pt '((3 13) (9 3) (17 15) (12 10)))
         (svg-circle svg (car pt) (cadr pt) 2.3 :fill ink))))
    (propertize " " 'display (lispm-ui-svg-image svg))))

(defun lispm-tractatus--rule (width &optional progress)
  "Return a line of WIDTH pixels, with an optional reading PROGRESS ratio."
  (let ((svg (svg-create (max 1 width) 4)))
    (svg-rectangle svg 0 1 width 1 :fill (lispm-tractatus--ink :ghost))
    (when progress
      (svg-rectangle svg 0 0 (max 3 (* width progress)) 3
                     :fill (lispm-tractatus--ink :a)))
    (propertize " " 'display (lispm-ui-svg-image svg))))

(defun lispm-tractatus--row (height text)
  "Return one row of HEIGHT pixels containing TEXT for the reading column."
  (cons (max height (+ 2 (frame-char-height))) text))

(defun lispm-tractatus--line (height &rest contents)
  "Insert CONTENTS on a line with a minimum HEIGHT in pixels."
  (insert (propertize " " 'display (list 'space :width '(0) :height (list height)
                                         :ascent 'center))
          (apply #'concat contents)
          (propertize "\n" 'line-height t)))

(defun lispm-tractatus--plate (image size margin &optional rows gap caption)
  "Insert a square IMAGE of SIZE pixels after MARGIN pixels.
In the wide layout, ROWS of typeset text begin GAP pixels beyond
the diagram.  CAPTION sits beneath it.  Prefer LispM UI's figure
component when available.  The Store's 0.17.0 release only has
the lower-level spacing controls and centered SVG images."
  (if (fboundp 'lispm-ui-figure)
      (insert (lispm-ui-figure image rows :width size :height size
                               :row-height 30 :gap (or gap 0) :indent margin
                               :caption caption))
    ;; Only the reader's own centered, square image and premeasured rows
    ;; reach this path.  Keep each band in the original mouse coordinates.
    (let ((inset (propertize " " 'display
                             `(space :width (,margin) :height (1) :ascent 100)))
          (column (lispm-ui-text-to (+ margin size (or gap 0))))
          (offset 0))
      (while (< offset size)
        (let* ((height (or (caar rows) 30))
               (band (min height (- size offset))))
          (insert inset (propertize " " 'rear-nonsticky t
                                   'display `((slice 0 ,offset ,size ,band) ,image)))
          (when (and rows (= band height))
            (let ((text (cdr (pop rows))))
              (unless (string-empty-p text) (insert column text))))
          (insert (propertize "\n" 'line-height t))
          (cl-incf offset band)))
      (when caption
        (let ((row (pop rows)))
          (lispm-tractatus--line (max 30 (or (car row) 0))
                                 inset caption (when row column) (cdr row))))
      (dolist (row rows)
        (lispm-tractatus--line (car row) column (cdr row))))))

(defun lispm-tractatus--layout (width height)
  "Choose margins, drawing and text measures for WIDTH and HEIGHT.
Return (WIDE MARGIN SIZE GAP COLUMN), all lengths in pixels."
  (let* ((wide (>= width 831))
         (margin (if wide (min 64 (/ width 32)) (min 30 (/ width 24))))
         (gap (if wide (min 80 (round (* width 0.052))) 0))
         (usable (- width (* margin 2) 6))
         (size (if wide
                   (min 860 (floor (* usable 0.55))
                        (max (floor (* usable 0.46)) (- height 154)))
                 (min usable (max 200 (floor (* height 0.46))))))
         (column (if wide (- usable gap size) usable)))
    (list wide margin (max 24 size) gap (max 70 column))))

(defface lispm-tractatus-heading
  '((t :inherit lispm-ui-title :height 1.22))
  "Topic title face in the reading column."
  :group 'lispm-tractatus)

(defface lispm-tractatus-prose
  '((t :height 1.12 :inherit variable-pitch))
  "Main text of a proposition."
  :group 'lispm-tractatus)

(defface lispm-tractatus-original
  '((t :inherit (shadow variable-pitch)))
  "German parallel text."
  :group 'lispm-tractatus)

(defun lispm-tractatus--button (text action &optional help face)
  "Return a focusable TEXT button with ACTION, hover HELP and FACE."
  (make-text-button text nil 'action (lambda (_) (funcall action))
                    'help-echo (or help text) 'follow-link t
                    'face (if lispm-tractatus--inks
                              (pcase face
                                ((or 'bold 'lispm-ui-title)
                                 (lispm-tractatus--face 'sans :ink 15 'bold))
                                ('error (lispm-tractatus--face 'sans :a 14 'bold))
                                ((or 'nil 'link) (lispm-tractatus--face 'sans :core 14 'medium))
                                (_ face))
                            (or face 'link))
                    'mouse-face (if lispm-tractatus--inks 'underline 'highlight)))

(defun lispm-tractatus--flow (lines width)
  "Wrap a list of styled LINES to WIDTH, preserving every button."
  (let (result)
    (dolist (line lines)
      (when line
        (let ((row ""))
          (dolist (part (split-string line "   +" t))
            (let ((joined (if (equal row "") part (concat row "    " part))))
              (when (and (not (equal row "")) (> (lispm-ui-text-width joined) width))
                (push row result)
                (setq joined part))
              (setq row joined)))
          (push row result))))
    (nreverse result)))

(defun lispm-tractatus--paragraph (text face width)
  "Wrap TEXT to WIDTH and retain the chosen FACE."
  (let ((body (replace-regexp-in-string
               "\\^{\\([0-9]+\\)}"
               (lambda (match)
                 (apply #'string
                        (mapcar (lambda (n) (aref "⁰¹²³⁴⁵⁶⁷⁸⁹" (- n ?0)))
                                (substring match 2 -1))))
               text t t)))
    (mapcar (lambda (s) (propertize s 'face face))
            (lispm-ui-text-wrap-pixels body (max 5 width) face))))

(defun lispm-tractatus--typeset (text face width height)
  "Set TEXT in FACE over WIDTH pixels with HEIGHT pixels between baselines."
  (mapcar (lambda (line) (lispm-tractatus--row height line))
          (lispm-tractatus--paragraph text face width)))

(defun lispm-tractatus--quotation (text face width height lang)
  "Fit TEXT in FACE to WIDTH and HEIGHT, avoiding isolated final words.
For a short passage with two lines, try a clause boundary in LANG,
then try a narrower measure while keeping exactly two lines."
  (let ((lines (lispm-tractatus--typeset text face width height)))
    (if (or (not (length= lines 2))
            (string-search "\n" text)
            (> (lispm-ui-text-width (cdadr lines)) (* 0.42 width)))
        lines
      (or (cl-loop for fraction in '(0.88 0.78 0.68 0.58)
                   for pair = (lispm-tractatus--typeset
                               text face (floor (* width fraction)) height)
                   when (and (length= pair 2)
                             (or (string-search
                                  (substring (cdar pair) -1)
                                  (lispm-tractatus-label "clause-marks" lang))
                                 (> (lispm-ui-text-width (cdadr pair)) (* 0.55 width))))
                   return pair)
          lines))))

(defun lispm-tractatus--passage (page lang width)
  "Set the printed number, topic and text of PAGE in LANG within WIDTH pixels."
  (let* ((text (lispm-tractatus-text page lang))
         (long (> (length text) (if (memq lang '(zh ja)) 72 185)))
         (style (if (memq lang '(zh ja)) lang 'roman))
         (size (if long 21 (if (< width 390) 24 28)))
         (id (lispm-tractatus--print (lispm-tractatus-page-id page) 'roman :a 40))
         (title (lispm-tractatus-title page lang))
         (face (lispm-tractatus--face 'sans :strong 16 'medium))
         (inline (< (+ (lispm-ui-text-width id) (lispm-ui-text-width title face) 22)
                    width)))
    (append
     (list (lispm-tractatus--row
            70 (if inline (concat id (lispm-tractatus--gap 20)
                                  (propertize title 'face face)) id)))
     (unless inline (lispm-tractatus--typeset title face width 28))
     (lispm-tractatus--quotation
      text (lispm-tractatus--face style :ink size)
      width (if (memq lang '(zh ja)) (+ size 24) (+ size 17)) lang))))

(provide 'lispm-tractatus-type)
;;; lispm-tractatus-type.el ends here
