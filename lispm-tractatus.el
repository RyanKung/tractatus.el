;;; lispm-tractatus.el --- Read the Tractatus inside LispM -*- lexical-binding: t; -*-
;; SPDX-License-Identifier: GPL-3.0-or-later

;; Version: 0.1.2
;; Author: Ryan Kung
;; Package-Requires: ((emacs "30.1") (lispm-ui "0.14.5"))
;; Keywords: multimedia, hypermedia
;; URL: https://github.com/RyanKung/tractatus.el

;;; Commentary:

;; M-x lispm-tractatus opens the reader in a single buffer.  The window
;; belongs to its host.  No Desktop session, browser or HTTP server is
;; needed.  See README.md for the local load path and key bindings.
;; The mode owns its history, including all levels of the same world.

;;; Code:

(require 'lispm-kit-commands)
(require 'lispm-kit-i18n)
(require 'lispm-ui-ask)
(require 'lispm-ui-view)
(require 'lispm-ui-layout)
(require 'lispm-ui-rich)
(require 'lispm-tractatus-drawing)
(require 'lispm-tractatus-terminal)
(require 'lispm-tractatus-type)

(defgroup lispm-tractatus nil
  "Explore the Tractatus in a connected world."
  :group 'multimedia)

(defcustom lispm-tractatus-state-file
  (locate-user-emacs-file "lispm-tractatus.eld")
  "Local file holding the last reading, or nil for a temporary session."
  :type '(choice (const :tag "Do not persist" nil) file))

(defvar-local lispm-tractatus--reading nil
  "Current reading, replaced on navigation or editing.")

(defvar-local lispm-tractatus--history nil
  "Previous readings, newest first, sharing unchanged facts.")

(defvar-local lispm-tractatus--drawing-now nil
  "Diagram currently accepting mouse events, or nil on a terminal.")

(defvar-local lispm-tractatus--dimensions nil
  "Last rendered width, height and flag for pixel-based illustration.")

(defun lispm-tractatus--language ()
  "Resolve a manual choice, otherwise use the host's language."
  (or (and lispm-tractatus--reading
           (lispm-tractatus-r-language lispm-tractatus--reading))
      (pcase (lispm-kit-system-language)
        ((or 'zh-Hans 'zh-Hant) 'zh)
        ('ja 'ja)
        ('de 'de)
        (_ (lispm-tractatus-locale)))))

(defun lispm-tractatus--tr (key)
  "Translate a message KEY for the current reading."
  (lispm-tractatus-label key (lispm-tractatus--language)))

(defun lispm-tractatus--load ()
  "Load the saved reading, falling back to page one for absent or stale data."
  (or (when (and lispm-tractatus-state-file
                 (file-readable-p lispm-tractatus-state-file))
        (condition-case nil
            (with-temp-buffer
              (insert-file-contents lispm-tractatus-state-file)
              (let* ((read-circle nil)
                     (data (read (current-buffer))))
                (and (lispm-tractatus--valid-reading-p data) data)))
          ((file-error invalid-read-syntax end-of-file wrong-type-argument
                       args-out-of-range) nil)))
      (lispm-tractatus-new)))

(defun lispm-tractatus--save ()
  "Write the current reading atomically, preserving bignum fact masks."
  (when lispm-tractatus-state-file
    (let* ((file (expand-file-name lispm-tractatus-state-file))
           (directory (file-name-directory file))
           (reading lispm-tractatus--reading)
           (print-length nil) (print-level nil)
           (coding-system-for-write 'utf-8-unix))
      (condition-case err
          (progn
            (make-directory directory t)
            (let ((temp (make-temp-file (expand-file-name ".tractatus-" directory))))
              (unwind-protect
                  (progn
                    (with-temp-file temp
                      (prin1 reading (current-buffer))
                      (insert "\n"))
                    (rename-file temp file t))
                (when (file-exists-p temp) (delete-file temp)))))
        (file-error (message "Tractatus · %s" (error-message-string err)))))))

(defun lispm-tractatus--accept (next &optional preference)
  "Replace the reading with NEXT and refresh the reader.
When PREFERENCE is non-nil, skip the undo history."
  (unless (equal next lispm-tractatus--reading)
    (unless preference
      (push lispm-tractatus--reading lispm-tractatus--history))
    (setq lispm-tractatus--reading next)
    (lispm-tractatus-render)
    (lispm-tractatus--save)))

(defun lispm-tractatus-back ()
  "Undo a navigation or edit while retaining the view and edition."
  (interactive)
  (when-let* ((old (pop lispm-tractatus--history))
              (copy (copy-lispm-tractatus-reading old))
              (now lispm-tractatus--reading))
    (setf (lispm-tractatus-r-language copy) (lispm-tractatus-r-language now)
          (lispm-tractatus-r-view copy) (lispm-tractatus-r-view now)
          (lispm-tractatus-r-german copy) (lispm-tractatus-r-german now))
    (lispm-tractatus--accept copy t)))

(defun lispm-tractatus--page ()
  "Return this buffer's open proposition."
  (lispm-tractatus-current lispm-tractatus--reading))

(defun lispm-tractatus--turn (index)
  "Turn to zero-based INDEX without resetting any facts."
  (when (and (natnump index) (< index (length (lispm-tractatus-pages))))
    (let ((next (copy-lispm-tractatus-reading lispm-tractatus--reading)))
      (setf (lispm-tractatus-r-index next) index)
      (lispm-tractatus--accept next))))

(defun lispm-tractatus-next ()
  "Read the next proposition."
  (interactive)
  (lispm-tractatus--turn (1+ (lispm-tractatus-r-index lispm-tractatus--reading))))

(defun lispm-tractatus-previous ()
  "Read the preceding proposition without undoing edits."
  (interactive)
  (lispm-tractatus--turn (1- (lispm-tractatus-r-index lispm-tractatus--reading))))

(defun lispm-tractatus--choose-page ()
  "Search by proposition number, topic or text and return the printed ID."
  (let* ((lang (lispm-tractatus--language))
         (items
          (cl-loop for page across (lispm-tractatus-pages)
                   for id = (lispm-tractatus-page-id page)
                   collect (cons (concat id "   " (lispm-tractatus-title page lang) "   "
                                         (string-replace "\n" " "
                                                         (lispm-tractatus-text page lang)))
                                 id)))
         (input (completing-read (concat (lispm-tractatus--tr "search-book") "  ") items)))
    (or (cdr (assoc-string input items)) (string-trim input))))

(defun lispm-tractatus-goto (id)
  "Read proposition ID, an exact printed number such as 4.001."
  (interactive (list (lispm-tractatus--choose-page)))
  (if-let* ((index (lispm-tractatus-index id)))
      (lispm-tractatus--turn index)
    (user-error "%s  %s" (lispm-tractatus--tr "no-matches") id)))

(defun lispm-tractatus--choose-language ()
  "Ask LispM for the edition, retaining a distinct system option."
  (let* ((names (cl-loop for (lang . _) in lispm-tractatus--editions
                         collect (cons lang (lispm-tractatus-label "language-name" lang))))
         (items (cons (cons 'auto (lispm-tractatus--tr "system-language")) names))
         (current (or (lispm-tractatus-r-language lispm-tractatus--reading) 'auto))
         (choice (lispm-ui-choose items current
                                  (if (mouse-event-p last-input-event)
                                      last-input-event (point))
                                  (lispm-tractatus--tr "reading-language"))))
    (or (car choice) current)))

(defun lispm-tractatus-language (language)
  "Set LANGUAGE to a supported symbol or use the system with `auto'."
  (interactive (list (lispm-tractatus--choose-language)))
  (let ((next (copy-lispm-tractatus-reading lispm-tractatus--reading)))
    (setf (lispm-tractatus-r-language next) (car (assq language lispm-tractatus--editions)))
    (lispm-tractatus--accept next t)))

(defun lispm-tractatus-german ()
  "Toggle the German parallel text."
  (interactive)
  (let ((next (copy-lispm-tractatus-reading lispm-tractatus--reading)))
    (setf (lispm-tractatus-r-german next) (not (lispm-tractatus-r-german next)))
    (lispm-tractatus--accept next t)))

(defun lispm-tractatus-view (&optional view)
  "Switch to VIEW, or alternate between the network and the matrix."
  (interactive)
  (let ((next (copy-lispm-tractatus-reading lispm-tractatus--reading)))
    (setf (lispm-tractatus-r-view next)
          (or view (if (eq (lispm-tractatus-r-view next) 'network) 'matrix 'network)))
    (lispm-tractatus--accept next t)))

(defun lispm-tractatus-zoom (path)
  "Visit the absolute branch PATH, including the empty outer path."
  (interactive (list (upcase (read-string "A / B   " (lispm-tractatus--path)))))
  (unless (let ((case-fold-search nil)) (string-match-p "\\`[AB]*\\'" path))
    (user-error "A / B"))
  (lispm-tractatus--accept (lispm-tractatus--zoom lispm-tractatus--reading path)))

(defun lispm-tractatus--path ()
  "Return the active frame's absolute path."
  (lispm-tractatus-r-path lispm-tractatus--reading))

(defun lispm-tractatus-enter-a ()
  "Descend one level into A."
  (interactive)
  (lispm-tractatus-zoom (concat (lispm-tractatus--path) "A")))

(defun lispm-tractatus-enter-b ()
  "Descend one level into B."
  (interactive)
  (lispm-tractatus-zoom (concat (lispm-tractatus--path) "B")))

(defun lispm-tractatus-up ()
  "Return to the parent while preserving a visible child alias."
  (interactive)
  (unless (string-empty-p (lispm-tractatus--path))
    (lispm-tractatus-zoom (substring (lispm-tractatus--path) 0 -1))))

(defun lispm-tractatus-root ()
  "Return to the outermost frame."
  (interactive)
  (lispm-tractatus-zoom ""))

(defun lispm-tractatus-pair ()
  "Magnify both branches at the selected suffix, or return to one."
  (interactive)
  (let* ((reading lispm-tractatus--reading)
         (address (lispm-tractatus-selection reading))
         (owner (car address))
         (path (if (string-empty-p owner) "A" owner)))
    (lispm-tractatus--accept
     (lispm-tractatus--focus reading path (cdr address)
                             (not (lispm-tractatus-r-paired reading))))))

(defun lispm-tractatus--pick (path id &optional node)
  "Select visible ID in PATH, optionally fixing NODE as the focus."
  (let* ((reading lispm-tractatus--reading)
         (next (lispm-tractatus--focus reading path id
                                       (lispm-tractatus-r-paired reading) node)))
    (unless (lispm-tractatus--symbolic-p reading)
      (setf (lispm-tractatus-r-basis next) id))
    (lispm-tractatus--accept next)))

(defun lispm-tractatus-select (id)
  "Select visible relation ID in the current frame."
  (interactive
   (let* ((items (cl-loop for edge across (lispm-tractatus-edges)
                          for id = (lispm-tractatus-edge-id edge)
                          collect (cons (lispm-tractatus--edge-name id) id)))
          (choice (completing-read
                   (concat (lispm-tractatus--tr "select-endpoints") "  ")
                   items nil t nil nil
                   (lispm-tractatus--edge-name
                    (lispm-tractatus-selected lispm-tractatus--reading)))))
     (list (cdr (assoc-string choice items)))))
  (lispm-tractatus--pick (lispm-tractatus--path) id))

(defun lispm-tractatus--flip (path id)
  "Toggle exactly one occurrence of visible ID in PATH and focus it."
  (let* ((r lispm-tractatus--reading)
         (on (lispm-tractatus--on-p r path id))
         (next (lispm-tractatus--focus r path id (lispm-tractatus-r-paired r))))
    (lispm-tractatus--accept (lispm-tractatus--edit next path id (not on)))))

(defun lispm-tractatus-toggle ()
  "Cut or reconnect only the selected stroke."
  (interactive)
  (lispm-tractatus--flip (lispm-tractatus--path)
                         (lispm-tractatus-selected lispm-tractatus--reading)))

(defun lispm-tractatus-apply (scope on)
  "Set every counterpart in SCOPE to ON, clearing narrower exceptions."
  (let* ((r lispm-tractatus--reading)
         (selection (lispm-tractatus-selection r)))
    (when (memq (cdr selection) (lispm-tractatus-strokes))
      (lispm-tractatus--accept
       (lispm-tractatus--edit r (car selection) (cdr selection) on scope)))))

(defun lispm-tractatus--counterpart (path id)
  "Flip ID at physical PATH without moving a visible comparison."
  (let* ((frame (lispm-tractatus--path))
         (alias (and (string-prefix-p frame path)
                     (lispm-tractatus--alias (substring path (length frame)) id))))
    (if alias (lispm-tractatus--flip frame alias)
      (lispm-tractatus--flip path id))))

(defun lispm-tractatus-project (letter)
  "Toggle projection of child LETTER, leaving its actual strokes unchanged."
  (interactive
   (list (upcase (read-char-choice "A / B  " '(?A ?B ?a ?b)))))
  (let* ((next (copy-lispm-tractatus-reading lispm-tractatus--reading))
         (facts (lispm-tractatus-r-facts next))
         (path (concat (lispm-tractatus--path) (char-to-string letter))))
    (setf (lispm-tractatus-r-facts next)
          (lispm-tractatus-set facts path -1
                                (not (lispm-tractatus-present-p facts path -1))))
    (lispm-tractatus--accept next)))

(defun lispm-tractatus--mismatch (letter)
  "Jump to the first differing stroke in outer picture LETTER."
  (when-let* ((r lispm-tractatus--reading)
              (diff (lispm-tractatus-mismatch (lispm-tractatus-r-facts r) "" letter)))
    (pcase-let ((`(,sign ,_ ,id) diff))
      (lispm-tractatus--accept (lispm-tractatus--focus r sign id (eq letter 'B))))))

(defun lispm-tractatus--dispatch (action)
  "Act on a diagram ACTION without reconstructing its path from screen pixels."
  (pcase action
    (`(zoom ,path) (lispm-tractatus-zoom path))
    (`(counterpart ,path ,id) (lispm-tractatus--counterpart path id))
    (`(edge ,path ,id)
     (let* ((r lispm-tractatus--reading)
            (target (lispm-tractatus-address path id))
            (current (lispm-tractatus-selection r)))
       (if (or (equal current target)
               (and (lispm-tractatus-r-paired r)
                    (= (cdr current) (cdr target))
                    (equal (car target) (lispm-tractatus--other (car current)))))
           (lispm-tractatus--flip path id)
         (lispm-tractatus--pick path id))))
    (`(node ,path ,node)
     (let ((edge (cl-find-if (lambda (e) (= node (lispm-tractatus-edge-a e)))
                             (lispm-tractatus-edges))))
       (lispm-tractatus--pick path (lispm-tractatus-edge-id edge) node)))))

(defun lispm-tractatus-click (event)
  "Follow a diagram EVENT using the hit map of the clicked window."
  (interactive "e")
  (let* ((pos (event-start event)) (window (posn-window pos))
         (xy (posn-object-x-y pos)))
    (when (and xy (window-live-p window))
      (select-window window)
      (when lispm-tractatus--drawing-now
        (lispm-tractatus--dispatch
         (lispm-tractatus-hit lispm-tractatus--drawing-now (car xy) (cdr xy)))))))

(define-derived-mode lispm-tractatus-mode lispm-ui-view-mode "Tractatus"
  "Read and edit one world through the Tractatus.
\\{lispm-tractatus-mode-map}"
  (setq-local lispm-tractatus--reading (lispm-tractatus--load)
              lispm-ui-view-render-function #'lispm-tractatus-render
              line-spacing 0
              truncate-lines nil
              word-wrap t)
  (add-hook 'window-size-change-functions #'lispm-tractatus--resize nil t))

(lispm-kit-define-commands lispm-tractatus-mode
  :menu "Tractatus"
  (lispm-tractatus-previous :key ("<left>" "p") :label (lispm-tractatus--tr "previous-proposition")
                            :button "←" :enabled (> (lispm-tractatus-r-index lispm-tractatus--reading) 0))
  (lispm-tractatus-next :key ("<right>" "n") :label (lispm-tractatus--tr "next-proposition")
                        :button "→" :enabled (< (1+ (lispm-tractatus-r-index lispm-tractatus--reading))
                                               (length (lispm-tractatus-pages))))
  (lispm-tractatus-goto :key ("i" "/") :label (lispm-tractatus--tr "index") :button t)
  (lispm-tractatus-language :key "l" :label (lispm-tractatus--tr "reading-language")
                            :button (lispm-tractatus--tr "language-name"))
  (lispm-tractatus-german :key "d" :label (lispm-tractatus--tr "german-original")
                          :style toggle :selected (lispm-tractatus-r-german lispm-tractatus--reading))
  (lispm-tractatus-back :key "u" :label (lispm-tractatus--tr "back") :button t
                        :enabled lispm-tractatus--history)
  "---"
  (lispm-tractatus-view :key "m" :label (lispm-tractatus--tr "view"))
  (lispm-tractatus-enter-a :key ("a" "A") :label (lispm-tractatus--tr "zoom-a"))
  (lispm-tractatus-enter-b :key ("b" "B") :label (lispm-tractatus--tr "zoom-b"))
  (lispm-tractatus-up :key ("<backspace>" "<escape>") :label (lispm-tractatus--tr "up"))
  (lispm-tractatus-root :key "0" :label (lispm-tractatus--tr "back-overview"))
  (lispm-tractatus-zoom :key "j" :label (lispm-tractatus--tr "enter"))
  (lispm-tractatus-pair :key "c" :label (lispm-tractatus--tr "left-to-right"))
  (lispm-tractatus-project :key "v" :label (lispm-tractatus--tr "topic-projection"))
  (lispm-tractatus-select :key "e" :label (lispm-tractatus--tr "topic-link"))
  (lispm-tractatus-edit-matches :key "s" :label (lispm-tractatus--tr "link-matches")
                                :enabled (memq (cdr (lispm-tractatus-selection
                                                    lispm-tractatus--reading))
                                               (lispm-tractatus-strokes)))
  (lispm-tractatus-toggle :key "x" :label (lispm-tractatus--edit-label)))

(keymap-set lispm-tractatus-mode-map "<lispm-tractatus-spot> <down-mouse-1>" #'lispm-tractatus-click)
(keymap-set lispm-tractatus-mode-map "<lispm-tractatus-spot> <mouse-1>" #'ignore)
(keymap-set lispm-tractatus-mode-map "<lispm-tractatus-spot> <drag-mouse-1>" #'ignore)

;;;; Fixed navigation and the reading column

(defun lispm-tractatus--header-button (command)
  "Render COMMAND from the mode's Kit declaration in the fixed header."
  (let* ((spec (seq-find (lambda (s) (eq (plist-get s :command) command))
                         (get 'lispm-tractatus-mode 'lispm-kit-commands)))
         (item (plist-get spec :button))
         (text (if (stringp item) item (funcall item)))
         (rule (plist-get spec :enabled))
         (disabled (and rule (not (funcall rule))))
         (map (make-sparse-keymap))
         (label (funcall (plist-get spec :label)))
         (tone (if disabled :pale :ink))
         (control
          (if (not lispm-tractatus--inks) (concat " " text " ")
            (pcase command
              ('lispm-tractatus-previous (lispm-tractatus--mark 'previous tone))
              ('lispm-tractatus-next (lispm-tractatus--mark 'next tone))
              ('lispm-tractatus-language
               (lispm-tractatus--print (concat text "  ▾") 'sans :ink 14 'medium))
              (_ (lispm-tractatus--print text 'sans tone 14 'medium))))))
    (keymap-set map "<header-line> <down-mouse-1>"
                (lambda (event)
                  (interactive "e")
                  (select-window (posn-window (event-start event)))
                  (unless disabled (call-interactively command))))
    (keymap-set map "<header-line> <mouse-1>" #'ignore)
    (keymap-set map "<header-line> <drag-mouse-1>" #'ignore)
    (propertize control 'local-map map 'pointer (if disabled 'arrow 'hand)
                'help-echo (concat label "  " (car (plist-get spec :key)))
                'mouse-face (unless disabled 'underline))))

(defun lispm-tractatus--header (width)
  "Fit the fixed navigation controls to WIDTH in display units."
  (let* ((gui lispm-tractatus--inks)
         (wide (>= width (if gui 840 76)))
         (index (lispm-tractatus-r-index lispm-tractatus--reading))
         (folio (format "%3d / %d" (1+ index) (length (lispm-tractatus-pages))))
         (pager (concat (lispm-tractatus--header-button 'lispm-tractatus-previous)
                        (lispm-tractatus--print folio 'mono :strong 13)
                        (lispm-tractatus--header-button 'lispm-tractatus-next)))
         (title (lispm-tractatus--tr "book-title"))
         (tools (string-join
                 (delq nil (list (when wide (lispm-tractatus--header-button
                                             'lispm-tractatus-back))
                                 (when (> width (if gui 475 53))
                                   (lispm-tractatus--header-button 'lispm-tractatus-goto))
                                 (lispm-tractatus--header-button 'lispm-tractatus-language)))
                 (lispm-tractatus--gap 24))))
    (if (not gui)
        (concat pager "  " (when wide title) "  " tools)
      (let* ((margin (cadr (lispm-tractatus--layout width 0)))
             (start (if wide (- (/ width 2) 82) margin))
             (end (- width margin (lispm-ui-text-width tools))))
        (concat (when wide
                  (concat (lispm-tractatus--gap margin)
                          (lispm-tractatus--mark 'book :a)
                          (lispm-tractatus--gap 14)
                          (lispm-ui-text-fit
                           (lispm-tractatus--print title 'roman :ink 21 'bold)
                           (- start margin 58))))
                (lispm-ui-text-to start) pager
                (when (> end (+ start 169)) (concat (lispm-ui-text-to end) tools)))))))

(defun lispm-tractatus--jump-button (id)
  "Make a reference to proposition ID with a preview in the echo area."
  (let ((page (aref (lispm-tractatus-pages) (lispm-tractatus-index id))))
    (lispm-tractatus--button
     id (lambda () (lispm-tractatus-goto id))
     (lispm-tractatus-text page (lispm-tractatus--language))
     (if (equal id (lispm-tractatus-page-id (lispm-tractatus--page)))
         'lispm-ui-title 'link))))

(defun lispm-tractatus--trail ()
  "Build a compact clickable trail of physical frame prefixes."
  (let* ((path (lispm-tractatus--path))
         (n (length path))
         (root (list :label (lispm-tractatus--tr "overview") :action #'lispm-tractatus-root))
         (tail
          (cl-loop for i from (max 1 (- n 5)) to n
                   collect (let ((prefix (substring path 0 i)))
                             (list :label (substring prefix -1)
                                   :action (lambda () (lispm-tractatus-zoom prefix)))))))
    (lispm-ui-breadcrumb (cons root tail) :max-items 6)))

(defun lispm-tractatus--tools (width)
  "Return the diagram toolbar and chapter links for WIDTH."
  (let* ((views (lispm-tractatus--view-switch))
         (trail (lispm-tractatus--trail))
         (zoom (concat (lispm-tractatus--button "A +" #'lispm-tractatus-enter-a)
                       "   " (lispm-tractatus--button "B +" #'lispm-tractatus-enter-b)))
         (book (mapconcat #'lispm-tractatus--jump-button '("1" "2" "3" "4" "5" "6" "7") "   "))
         (pieces (list views trail zoom))
         (left (string-join pieces "    ")))
    (cond ((> width (+ (lispm-ui-text-width left) (lispm-ui-text-width book)
                       6))
           (lispm-ui-hstack (list left 'flex book) :width (- width 4)))
          ((> (lispm-ui-text-width left) width) (concat views "\n  " trail "  " zoom))
          (t left))))

(defun lispm-tractatus--chapter-strip ()
  "Mark the whole current section, including all its decimal propositions."
  (let ((current (substring (lispm-tractatus-page-id (lispm-tractatus--page)) 0 1)))
    (mapconcat
     (lambda (id)
       (let ((button (lispm-tractatus--jump-button id))
             (active (equal current id)))
         (put-text-property 0 (length button) 'face
                            (lispm-tractatus--face 'mono (if active :a :strong)
                                                   15 (if active 'bold 'normal)) button)
         button))
     '("1" "2" "3" "4" "5" "6" "7") (lispm-tractatus--gap 20))))

(defun lispm-tractatus--view-switch ()
  "Make a selectable pair of illustrated diagram names."
  (mapconcat
   (lambda (entry)
     (let* ((view (car entry))
            (active (eq view (lispm-tractatus-r-view lispm-tractatus--reading)))
            (ink (if active :core :strong))
            (name (lispm-tractatus--tr (cdr entry))))
       (lispm-tractatus--button
        (if lispm-tractatus--inks
            (concat (lispm-tractatus--mark view ink) (lispm-tractatus--gap 7) name)
          (if active (concat "[" name "]") name))
        (lambda () (lispm-tractatus-view view)) (concat name "  m")
        (if lispm-tractatus--inks
            (lispm-tractatus--face 'sans ink 15 (if active 'bold 'normal))
          (if active 'bold 'link)))))
   '((network . "network") (matrix . "matrix")) (lispm-tractatus--gap 23)))

(defun lispm-tractatus--location (width)
  "Offer the active branch and its ancestors in WIDTH pixels."
  (let* ((path (lispm-tractatus--path))
         (n (length path))
         (count (min n (max 0 (/ (- width 95) 31))))
         (name (lispm-tractatus--tr "overview"))
         (root (lispm-tractatus--button
                (if (< width 95) "⌂" name) #'lispm-tractatus-root name
                (lispm-tractatus--face 'sans :strong 14))))
    (if (zerop n) root
      (concat root (when (< count n) " …")
              (mapconcat
               (lambda (i)
                 (let ((p (substring path 0 i)))
                   (concat (lispm-tractatus--print "  ›  " 'sans :grey 13)
                           (lispm-tractatus--button
                            (substring p -1) (lambda () (lispm-tractatus-zoom p)) p
                            (lispm-tractatus--face 'mono (lispm-tractatus--tone p)
                                                   14 'bold)))))
               (number-sequence (1+ (- n count)) n))))))

(defun lispm-tractatus--toolbar (width margin size gap wide)
  "Place view and chapter navigation within WIDTH.
MARGIN and GAP surround the figure of SIZE in the WIDE layout."
  (let* ((r lispm-tractatus--reading)
         (views (lispm-tractatus--view-switch))
         (space (- (if wide size (- width (* 2 margin))) (lispm-ui-text-width views) 34))
         (trail (when (> space 54) (lispm-tractatus--location space)))
         (chapters (lispm-tractatus--chapter-strip)))
    (lispm-tractatus--line
     17 (lispm-tractatus--gap margin)
     (lispm-tractatus--rule (- width (* 2 margin) 6)
                           (/ (1+ (lispm-tractatus-r-index r))
                              (float (length (lispm-tractatus-pages))))))
    (lispm-tractatus--line
     45 (lispm-tractatus--gap margin) views
     (when trail (concat (lispm-tractatus--gap 32) trail))
     (when wide (concat (lispm-ui-text-to (+ margin size gap)) chapters)))))

(defun lispm-tractatus--edit-label ()
  "Name the next edit on the selected physical stroke."
  (let ((r lispm-tractatus--reading))
    (lispm-tractatus--tr
     (if (and r (lispm-tractatus--on-p r (lispm-tractatus-r-path r)
                                        (lispm-tractatus-selected r)))
         "cut" "rejoin"))))

(defun lispm-tractatus--boolean (value)
  "Render the truth VALUE in the current edition."
  (let ((text (lispm-tractatus--tr (if value "true" "false"))))
    (if lispm-tractatus--inks
        (lispm-tractatus--print text 'sans (if value :core :a) 15 'medium)
      (propertize text 'face (if value 'success 'error)))))

(defun lispm-tractatus--judgment (path letter)
  "Make the recursive verdict for LETTER at PATH, with a mismatch link."
  (let* ((facts (lispm-tractatus-r-facts lispm-tractatus--reading))
         (name (symbol-name letter))
         (missing (not (lispm-tractatus-present-p facts (concat path name) -1)))
         (count (lispm-tractatus-differences facts path letter))
         (valid (eql count 0))
         (status (cond (missing (lispm-tractatus--tr "unmapped"))
                       (valid (lispm-tractatus--boolean t))
                       (t (concat (lispm-tractatus--boolean nil)
                                  (format " (%s)" (if (eq count 'infinite) "∞" count)))))))
    (concat (if lispm-tractatus--inks
                (lispm-tractatus--print name 'mono :ink 15 'bold)
              (propertize name 'face 'bold)) "  "
            (if (or missing valid (not (equal path ""))) status
              (lispm-tractatus--button
               status (lambda () (lispm-tractatus--mismatch letter))
               (if (eq count 'infinite)
                   (lispm-tractatus--tr "infinite-differences")
                 (string-replace "{0}" (number-to-string count)
                                 (lispm-tractatus--tr "differences"))) 'error)))))

(defun lispm-tractatus--judgments (path)
  "Show both full-tree judgments at PATH, independent of rendering depth."
  (let* ((label (lispm-tractatus--tr (if (equal path "") "outermost" "this-level")))
         (a (lispm-tractatus--judgment path 'A))
         (b (lispm-tractatus--judgment path 'B)))
    (if (not lispm-tractatus--inks)
        (concat (propertize label 'face 'shadow) "    " a "    " b)
      (let ((key (lispm-tractatus--print label 'sans :strong 14)))
        (concat key (lispm-tractatus--gap (max 12 (- 91 (lispm-ui-text-width key))))
                a (lispm-tractatus--gap (max 12 (- 108 (lispm-ui-text-width a)))) b)))))

(defun lispm-tractatus--conjunction (reading)
  "Read κ at the active frame of READING from both physical inputs."
  (let* ((path (lispm-tractatus-r-path reading))
         (facts (lispm-tractatus-r-facts reading))
         (intact (and (lispm-tractatus-present-p facts path 139)
                      (lispm-tractatus-present-p facts path 141)))
         (projected (and (lispm-tractatus-present-p facts (concat path "A") -1)
                         (lispm-tractatus-present-p facts (concat path "B") -1))))
    (concat (if lispm-tractatus--inks
                (concat (lispm-tractatus--print "κ" 'roman :strong 20 nil t)
                        (lispm-tractatus--gap 81)
                        (lispm-tractatus--print "A ∧ B" 'mono :ink 15)
                        (lispm-tractatus--gap 20))
              "κ   A ∧ B   ")
            (cond ((not intact) (lispm-tractatus--tr "incomplete-sign"))
                  ((not projected) (lispm-tractatus--tr "unmapped"))
                  (t (lispm-tractatus--boolean
                      (and (eql 0 (lispm-tractatus-differences facts path 'A))
                           (eql 0 (lispm-tractatus-differences facts path 'B)))))))))

(defconst lispm-tractatus--edits
  '((cut-chain "cut-chain" orbit nil) (rejoin-chain "rejoin-chain" orbit t)
    (cut-all "cut-everywhere" global nil) (rejoin-all "rejoin-everywhere" global t))
  "Menu IDs, translations, scopes and desired states of repeated edits.")

(defun lispm-tractatus-edit-matches ()
  "Apply one chosen edit to a chain or all copies of the selected stroke."
  (interactive)
  (let* ((items (mapcar (lambda (entry)
                          (cons (car entry) (lispm-tractatus--tr (cadr entry))))
                        lispm-tractatus--edits))
         (choice (lispm-ui-choose items nil
                                  (if (mouse-event-p last-input-event)
                                      last-input-event (point))
                                  (lispm-tractatus--tr "link-matches"))))
    (when-let* ((entry (assq (car choice) lispm-tractatus--edits)))
      (lispm-tractatus-apply (nth 2 entry) (nth 3 entry)))))

(defun lispm-tractatus--scope-buttons (scope)
  "Return cut and rejoin commands for SCOPE."
  (let ((all (eq scope 'global)))
    (concat (lispm-tractatus--button
             (lispm-tractatus--tr (if all "cut-everywhere" "cut-chain"))
             (lambda () (lispm-tractatus-apply scope nil)))
            "    "
            (lispm-tractatus--button
             (lispm-tractatus--tr (if all "rejoin-everywhere" "rejoin-chain"))
             (lambda () (lispm-tractatus-apply scope t))))))

(defun lispm-tractatus--trace (owner id)
  "Give editable counterparts of the stroke ID at OWNER."
  (let* ((r lispm-tractatus--reading)
         (tail (if (string-empty-p owner) "" (substring owner 1)))
         (a (concat "A" tail)) (b (concat "B" tail))
         (paths (append (list (concat "A" owner) owner)
                        (when (string-prefix-p "A" owner) (list tail))
                        (list a b)))
         (pair (if (lispm-tractatus-r-paired r) (lispm-tractatus--tr "zoom-out")
                 (lispm-tractatus--tr "left-to-right"))))
    (list
     (mapconcat
      (lambda (path)
        (let ((on (lispm-tractatus--on-p r path id)))
          (lispm-tractatus--button
           (concat (if on "● " "○ ") (lispm-tractatus--path-id path))
           (lambda () (lispm-tractatus--counterpart path id))
           (format "%s@%s   %s" path id (lispm-tractatus--tr (if on "cut" "rejoin")))
           (if lispm-tractatus--inks
               (lispm-tractatus--face 'mono
                                      (cond ((equal path owner) :ink)
                                            ((string-prefix-p "A" path) :a)
                                            ((string-prefix-p "B" path) :b)
                                            (t :core)) 13 'medium)
             (if (equal path owner) 'bold 'link)))))
      (seq-uniq paths) "   ")
     (unless lispm-tractatus--inks
       (lispm-tractatus--button
        (concat pair "  " (lispm-tractatus--path-id a) " ↤ " (lispm-tractatus--path-id b))
        #'lispm-tractatus-pair))
     (unless lispm-tractatus--inks (lispm-tractatus--scope-buttons 'orbit))
     (unless lispm-tractatus--inks (lispm-tractatus--scope-buttons 'global)))))

(defun lispm-tractatus--logic (reading)
  "Read the current truth condition over the same facts in READING."
  (let* ((p (lispm-tractatus-r-basis reading))
         (q (lispm-tractatus--next-edge p))
         (page (lispm-tractatus-current reading))
         (scene (lispm-tractatus-page-scene page))
         (mask (lispm-tractatus--operation page))
         (path (lispm-tractatus-r-path reading)))
    (cl-labels
        ((input (letter id)
           (lispm-tractatus--button
            (concat letter "  " (lispm-tractatus--edge-name id) "  "
                    (if (lispm-tractatus--on-p reading path id) "●" "○"))
            (lambda () (lispm-tractatus--flip path id)))))
      (pcase scene
        ('picture
         (let* ((atomic (member (lispm-tractatus-page-id page)
                                '("4.21" "4.22" "4.221" "4.23" "4.24" "4.25")))
                (target (if atomic 12 8))
                (intact (and (lispm-tractatus--on-p reading path 12)
                             (or atomic (lispm-tractatus--on-p reading path 31)))))
           (list (concat (if atomic "j → k" "j → k → l") "    ↦    "
                         (lispm-tractatus-mask-name target) "    "
                         (if intact (lispm-tractatus--boolean
                                     (lispm-tractatus--truth reading target))
                           (lispm-tractatus--tr "incomplete-sign")))
                 (concat (input "p" p) (unless atomic (concat "     " (input "q" q)))))))
        ((or 'logic 'language)
         (list (concat (input "p" p) "     " (input "q" q))
               (concat (cdr (lispm-tractatus--formula page))
                       "    " (lispm-tractatus--boolean (lispm-tractatus--truth reading mask))
                       (when (and (= mask 15)
                                  (memq 'contradiction (lispm-tractatus-page-terms page)))
                         (concat "     p ∧ ¬p    " (lispm-tractatus--boolean nil))))))))))

(defun lispm-tractatus--detail ()
  "Compose the interaction lines for the open passage."
  (let* ((r lispm-tractatus--reading)
         (id (lispm-tractatus-selected r))
         (path (lispm-tractatus--path))
         (address (lispm-tractatus-selection r))
         (stroke (cdr address))
         (tree (memq stroke (lispm-tractatus-strokes)))
         (on (lispm-tractatus--on-p r path id))
         (recursive (or tree (lispm-tractatus--recursive-p r)
                        (not (string-empty-p path)) (lispm-tractatus-r-facts r))))
    (unless (memq 'silence (lispm-tractatus-page-terms (lispm-tractatus--page)))
      (append
       (unless lispm-tractatus--inks
         (list (concat (lispm-tractatus--button
                 (lispm-tractatus--edge-name id) #'lispm-tractatus-select
                 (lispm-tractatus--tr "select-endpoints") 'lispm-ui-title)
                "    " (lispm-tractatus--tr (if on "present" "absent")) "    "
                (lispm-tractatus--button (lispm-tractatus--edit-label)
                                         #'lispm-tractatus-toggle))))
       (lispm-tractatus--logic r)
       (when recursive
         (list (lispm-tractatus--judgments "")
               (unless (string-empty-p path) (lispm-tractatus--judgments path))
               (when (or (memq stroke '(139 141))
                         (equal (lispm-tractatus-page-id (lispm-tractatus--page)) "4.001"))
                 (lispm-tractatus--conjunction r))))
       (when tree (lispm-tractatus--trace (car address) stroke))))))

(defun lispm-tractatus--column (width)
  "Set the proposition and references in WIDTH pixels or columns."
  (let* ((r lispm-tractatus--reading)
         (page (lispm-tractatus--page))
         (lang (lispm-tractatus--language))
         (id (lispm-tractatus-page-id page))
         (parallel (not (eq lang 'de)))
         (open (lispm-tractatus-r-german r))
         (heading (concat id "    " (lispm-tractatus-title page lang))))
    (append
     (list "")
     (lispm-tractatus--paragraph heading 'lispm-tractatus-heading width)
     (list "")
     (lispm-tractatus--paragraph (lispm-tractatus-text page lang) 'lispm-tractatus-prose width)
     (list "")
     (lispm-tractatus--flow (lispm-tractatus--detail) width)
     (when parallel
       (append
        (list "" (lispm-tractatus--button
                  (concat (if open "▾  " "▸  ") (lispm-tractatus--tr "german-original"))
                  #'lispm-tractatus-german nil 'lispm-ui-title))
        (when open
          (lispm-tractatus--paragraph (lispm-tractatus-text page 'de)
                                      'lispm-tractatus-original width))))
     (list "" (propertize (lispm-tractatus--tr "cross-references") 'face 'shadow))
     (lispm-tractatus--flow
      (list (mapconcat #'lispm-tractatus--jump-button
                       (lispm-tractatus-references page) "    ")) width))))

;;;; A single buffer with a resizable illustration and live text

(defun lispm-tractatus--measure (window)
  "Return WINDOW's width, height and whether its frame can draw SVG.
Measure in text cells on a terminal or a graphical frame without SVG.
Cache the unit flag with the dimensions so a display change redraws
even if the numerical width and height happen to match."
  (let* ((frame (window-frame window))
         (pixels (and (display-graphic-p frame) (not (lispm-ui-tty-p frame)))))
    (list (window-body-width window pixels)
          (window-body-height window pixels)
          pixels)))

(defun lispm-tractatus--resize (window)
  "Reflow a changed WINDOW once, keeping the same world and passage."
  (when (and (eq (current-buffer) (window-buffer window))
             (not (equal lispm-tractatus--dimensions (lispm-tractatus--measure window))))
    (lispm-tractatus-render window)))

(defun lispm-tractatus--diagram-image (size)
  "Create a native LispM image with mouse regions at SIZE pixels."
  (let* ((drawing (lispm-tractatus-draw lispm-tractatus--reading
                                        (lispm-tractatus--language) size))
         (image (lispm-ui-svg-image (lispm-tractatus-d-svg drawing))))
    (setq lispm-tractatus--drawing-now drawing)
    (append image (list :map (lispm-tractatus-d-targets drawing)))))

(defun lispm-tractatus--parallel (width)
  "Set German text and any numbered footnotes within WIDTH pixels."
  (unless (eq (lispm-tractatus--language) 'de)
    (let* ((open (lispm-tractatus-r-german lispm-tractatus--reading))
           (edition (lispm-tractatus-text (lispm-tractatus--page) 'de))
           (note (string-match "\n\\^{[0-9]+}" edition))
           (toggle (lispm-tractatus--button
                    (concat (lispm-tractatus--tr "german-original") (if open "   ▾" "   ▸"))
                    #'lispm-tractatus-german nil
                    (lispm-tractatus--face 'sans :core 13 'bold))))
      (append
       (list (lispm-tractatus--row 25 "")
             (lispm-tractatus--row 29 toggle))
       (when open
         (append
          (lispm-tractatus--typeset
           (substring edition 0 note)
           (lispm-tractatus--face 'roman :strong 19 nil t) width 27)
          (when note
            (cons (lispm-tractatus--row 18 "")
                  (lispm-tractatus--typeset
                   (substring edition (1+ note))
                   (lispm-tractatus--face 'roman :strong 15) width 22)))))))))

(defun lispm-tractatus--references (width)
  "Set the live cross-references within WIDTH."
  (let ((ids (lispm-tractatus-references (lispm-tractatus--page))))
    (when ids
      (append
       (list (lispm-tractatus--row 24 "")
             (lispm-tractatus--row 29 (lispm-tractatus--print
                                      (lispm-tractatus--tr "cross-references") 'sans :strong 13 'bold)))
       (mapcar (lambda (line) (lispm-tractatus--row 29 line))
               (lispm-tractatus--flow
                (list (mapconcat #'lispm-tractatus--jump-button ids "    ")) width))))))

(defun lispm-tractatus--inspector (width)
  "Set truth conditions, comparisons and matching addresses in WIDTH pixels."
  (let* ((rows (lispm-tractatus--detail))
         (lines (lispm-tractatus--flow rows width)))
    (when lines
      (cons (lispm-tractatus--row 40 (lispm-tractatus--rule width))
            (mapcar (lambda (line) (lispm-tractatus--row 27 line)) lines)))))

(defun lispm-tractatus--link-actions (reading)
  "Return branch comparison and scope controls when READING a repeated stroke."
  (when (memq (cdr (lispm-tractatus-selection reading)) (lispm-tractatus-strokes))
    (concat
     (lispm-tractatus--gap 17)
     (lispm-tractatus--button
      (if (lispm-tractatus-r-paired reading)
          (lispm-tractatus--tr "zoom-out") "A ↔ B")
      #'lispm-tractatus-pair (concat (lispm-tractatus--tr "left-to-right") "  c"))
     (lispm-tractatus--gap 17)
     (lispm-tractatus--button
      (concat (lispm-tractatus--tr "link-matches") "  ▾") #'lispm-tractatus-edit-matches))))

(defun lispm-tractatus--caption (size)
  "Place the editable relation and legend below the illustration of SIZE."
  (let* ((reading lispm-tractatus--reading)
         (id (lispm-tractatus-selected reading))
         (on (lispm-tractatus--on-p reading (lispm-tractatus--path) id))
         (matrix (eq (lispm-tractatus-r-view reading) 'matrix))
         (legend (lispm-tractatus--print
                  (concat (if matrix "■  " "━━  ") (lispm-tractatus--tr "present")
                          (if matrix "      □  " "      ┄┄  ") (lispm-tractatus--tr "absent")
                          (when matrix (concat "      " (lispm-tractatus--tr "row-column"))))
                  'sans :strong 13))
         (link (concat
                (lispm-tractatus--button
                 (lispm-tractatus--edge-name id) #'lispm-tractatus-select
                 (lispm-tractatus--tr "select-endpoints")
                 (lispm-tractatus--face 'roman :mark 21 'bold t))
                (lispm-tractatus--gap 17)
                (lispm-tractatus--print (lispm-tractatus--tr (if on "present" "absent"))
                                        'sans :ink 14)
                (lispm-tractatus--gap 17)
                (lispm-tractatus--button (lispm-tractatus--edit-label)
                                         #'lispm-tractatus-toggle)
                (lispm-tractatus--link-actions reading))))
    (unless (memq 'silence (lispm-tractatus-page-terms (lispm-tractatus--page)))
      (cond ((< (+ (lispm-ui-text-width legend) (lispm-ui-text-width link) 25) size)
             (lispm-ui-hstack (list link 'flex legend) :gap 'none :width size))
            ((< (lispm-ui-text-width link) size) link)
            (t (concat (lispm-tractatus--button
                        (lispm-tractatus--edge-name id) #'lispm-tractatus-toggle)
                       (lispm-tractatus--link-actions reading)))))))

(defun lispm-tractatus--insert-graphic (width height)
  "Lay out one complete illustrated page within WIDTH and HEIGHT."
  (pcase-let* ((`(,wide ,margin ,size ,gap ,column)
                (lispm-tractatus--layout width height))
               (passage (lispm-tractatus--passage
                         (lispm-tractatus--page) (lispm-tractatus--language) column))
               (rows (append (when wide passage)
                             (lispm-tractatus--parallel column)
                             (lispm-tractatus--inspector column)
                             (lispm-tractatus--references column)))
               (image (lispm-tractatus--diagram-image size)))
    (lispm-tractatus--toolbar width margin size gap wide)
    (if wide
        (lispm-tractatus--plate image size margin rows gap (lispm-tractatus--caption size))
      (dolist (row passage)
        (lispm-tractatus--line (car row) (lispm-tractatus--gap margin) (cdr row)))
      (lispm-tractatus--line 22 "")
      (lispm-tractatus--plate image size (max 0 (/ (- width size) 2)))
      (lispm-tractatus--line 36 (lispm-tractatus--gap margin)
                             (lispm-tractatus--caption column))
      (dolist (row rows)
        (lispm-tractatus--line (car row) (lispm-tractatus--gap margin) (cdr row))))))

(defun lispm-tractatus--insert-terminal (width)
  "Place text before the keyboard-accessible relation diagram at WIDTH."
  (let* ((r lispm-tractatus--reading)
         (page (lispm-tractatus--page))
         (path (lispm-tractatus--path))
         (paths (if (lispm-tractatus-r-paired r)
                    (list (concat "A" (substring path 1)) (concat "B" (substring path 1)))
                  (list path))))
    (setq lispm-tractatus--drawing-now nil)
    (insert (string-join (lispm-tractatus--column (- width 2)) "\n") "\n\n")
    (dolist (branch paths)
      (insert (propertize (if (equal branch "") (lispm-tractatus--tr "overview") branch)
                          'face 'bold)
              "\n")
      (let ((diagram (lispm-tractatus-terminal
                      page (lispm-tractatus--language) branch (lispm-tractatus-selected r)
                      (lispm-tractatus-r-facts r) (lispm-tractatus-r-view r) width)))
        (when (lispm-tractatus-r-paired r)
          (let ((owner branch))
            (put-text-property 0 (length diagram) 'action
                               (lambda (id) (lispm-tractatus--pick owner id)) diagram)))
        (insert diagram "\n\n")))))

(defvar-local lispm-tractatus--rendering nil
  "Non-nil while a size change can interrupt a render in this buffer.")

(defun lispm-tractatus-render (&optional window)
  "Refresh WINDOW once, including when measuring text triggers redisplay."
  (unless lispm-tractatus--rendering
    (let ((lispm-tractatus--rendering t))
      (lispm-tractatus--render-window window))))

(defun lispm-tractatus--render-window (window)
  "Compose WINDOW from the buffer's reading without changing its history."
  (let* ((target (or window (get-buffer-window) (selected-window)))
         (size (lispm-tractatus--measure target))
         (width (car size))
         (r lispm-tractatus--reading)
         (gui (nth 2 size))
         (inhibit-read-only t)
         (lispm-ui-current-palette
          (or lispm-ui-current-palette
              (lispm-ui-derive-palette "#ffffff" "#202529" "#666666" "#0b7776"))))
    (setq lispm-tractatus--dimensions size)
    (if gui (lispm-tractatus--paper) (lispm-tractatus--reset-paper))
    (setq-local header-line-format (list (lispm-tractatus--header width))
                mode-line-format
                (unless gui
                  (list "  " (lispm-tractatus--tr "book-title") "    "
                        (lispm-tractatus-page-id (lispm-tractatus--page))
                        "     " (lispm-tractatus--tr "topic-link") "   "
                        (lispm-tractatus--edge-name (lispm-tractatus-selected r))
                        "    " (lispm-tractatus--path-id (lispm-tractatus--path)))))
    (atomic-change-group
      (erase-buffer)
      (if gui (lispm-tractatus--insert-graphic width (cadr size))
        (insert "  " (lispm-tractatus--tools width) "\n")
        (lispm-tractatus--insert-terminal width)))
    (goto-char (point-min))
    (when (eq (window-buffer target) (current-buffer))
      (set-window-start target (point-min)))
    (set-buffer-modified-p nil)
    (force-mode-line-update)))

;;;###autoload
(defun lispm-tractatus (&optional id)
  "Open the independent Tractatus reader, optionally at proposition ID."
  (interactive)
  (let ((buffer (get-buffer-create "*Tractatus*")))
    (when (and (display-graphic-p) (not lispm-ui-current-palette))
      (lispm-ui-palette-update))
    (switch-to-buffer buffer)
    (unless (derived-mode-p 'lispm-tractatus-mode)
      ;; The parent paints its initial surface before running a mode hook.
      (let ((lispm-ui-view-surface nil))
        (lispm-tractatus-mode))
      (setq-local lispm-ui-view-surface nil))
    (when id (lispm-tractatus-goto id))
    (lispm-tractatus-render)
    buffer))

(provide 'lispm-tractatus)
;;; lispm-tractatus.el ends here
