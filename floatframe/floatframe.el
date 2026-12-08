;;; floatframe.el --- styled floating buffer at point (posframe wrapper) -*- lexical-binding: t; -*-
;;
;; A small wrapper over `posframe' so other plugins can show text in a floating
;; child frame at point without depending on posframe directly.  One reusable
;; buffer keeps repeated previews from leaking buffers.
;;
;; posframe is a SOFT dependency: when it is not installed everything here is a
;; quiet no-op, so the config still loads on a terminal or a bare Emacs.  The
;; package itself is installed from MELPA by use-package in init.el.
;;
;; Used by the texpreview plugin (math preview).  No key bindings live here;
;; bindings go in keybinds.el.

;;; Code:

(require 'cl-lib)
(require 'seq)

(defgroup floatframe nil
  "Show text in a floating frame at point."
  :group 'frames)

(defcustom floatframe-buffer-name " *floatframe*"
  "Name of the buffer shown in the float.
Leading space keeps it out of buffer lists."
  :type 'string)

(defcustom floatframe-face 'floatframe-face
  "Face used for the float's contents.
Must be fixed-pitch: grid alignment (e.g. utftex box drawing) depends on every
glyph occupying the same width."
  :type 'face)

(defcustom floatframe-parameters
  '(:internal-border-width 1
    :min-width 20)
  "Extra `posframe-show' arguments applied to every float.
A plist: `posframe-show' takes keyword arguments."
  :type 'plist)

(defcustom floatframe-poshandler #'floatframe-poshandler
  "Position handler used for every float.
The default keeps the float off the character under point; see
`floatframe-poshandler'."
  :type '(choice (function-item floatframe-poshandler)
                 (function :tag "Other posframe poshandler")))

(defun floatframe--choose-side (cursor-row total-rows float-height)
  "Return :above or :below for a float beside CURSOR-ROW.
CURSOR-ROW and TOTAL-ROWS are 0-based counts of the visible window.  The float
is placed on whichever side has more room: rows above the cursor are
CURSOR-ROW, rows below are TOTAL-ROWS - CURSOR-ROW - 1 (the cursor's own row is
neither).  A tie resolves to :above.  FLOAT-HEIGHT is accepted for callers that
want to require the float actually fit; the comparison itself is by region
size, as specified."
  (ignore float-height)
  (let* ((above cursor-row)
         (below (max 0 (- total-rows cursor-row 1))))
    (if (>= above below) :above :below)))

(defun floatframe-poshandler (info)
  "Place the float one cell up and one cell right of the cursor in INFO.
This mirrors the nvim config's `styles.snacks_image = { relative = \"cursor\",
row = 1, col = 1 }': the float's bottom-left corner sits just above and to the
right of the character under point, so the character stays readable.

Boundary handling: if that position would overflow the bottom of the frame, the
float flips to sit one cell DOWN and one cell right instead.  X is clamped to
the frame's right edge, like posframe's own point poshandlers.

INFO is posframe's positioning plist (see `posframe-show')."
  (let* ((window (plist-get info :parent-window))
         (xmax (plist-get info :parent-frame-width))
         (ymax (plist-get info :parent-frame-height))
         (width (or (plist-get info :posframe-width) 0))
         (height (or (plist-get info :posframe-height) 0))
         (position-info (plist-get info :position))
         (position-info (if (integerp position-info)
                            (posn-at-point position-info window)
                          position-info))
         (x-pixel-offset (or (plist-get info :x-pixel-offset) 0))
         (y-pixel-offset (or (plist-get info :y-pixel-offset) 0))
         (font-height (or (plist-get info :font-height) 16))
         (char-width (or (and (fboundp 'window-font-width)
                              (with-selected-window (or window (selected-window))
                                (window-font-width)))
                         8))
         ;; Pixel origin of the character under point.
         (x (+ (car (window-inside-pixel-edges window))
               (- (or (car (posn-x-y position-info)) 0)
                  (or (car (posn-object-x-y position-info)) 0))
               x-pixel-offset))
         (y-top (+ (cadr (window-pixel-edges window))
                   (or (plist-get info :tab-line-height) 0)
                   (or (plist-get info :header-line-height) 0)
                   (- (or (cdr (posn-x-y position-info)) 0)
                      (or (cdr (posn-object-x-y position-info)) 0))
                   y-pixel-offset))
         (y-bottom (+ y-top font-height))
         ;; One cell right of the cursor's own cell.
         (want-x (+ x char-width))
         ;; Which side has more room?  Compare with the window's row count, not
         ;; the frame's, so headers/mode-lines and other windows do not skew it.
         (cursor-row (or (cdr (posn-col-row position-info))
                         (cdr (posn-x-y position-info))
                         0))
         (total-rows (if window
                         (window-body-height window)
                       (or (plist-get info :parent-frame-height) 0)))
         (side (floatframe--choose-side cursor-row total-rows height))
         ;; One cell ABOVE: y-top is the cursor row's top edge, so a float of
         ;; HEIGHT ending there starts at y-top - height; its bottom row is the
         ;; row above the cursor.
         (up-y (- y-top height))
         ;; One cell BELOW: the float's top row is the row after the cursor's.
         (down-y (+ y-top font-height)))
    (cons (max 0 (min want-x (max 0 (- xmax width))))
          (max 0 (pcase side
                   (:above up-y)
                   (_ down-y))))))

;; A fixed-pitch face is mandatory for character-grid content.  Deriving from
;; `fixed-pitch' keeps the user's colours while forcing a monospace font.
(defface floatframe-face
  `((t :inherit (fixed-pitch)
       :background "#2b2b2b"
       :foreground "#ff4400"))
  "Face for floating text, fixed-pitch with the config's dark/orange palette.")

(defun floatframe--buffer-name ()
  "Return the name of the float buffer."
  floatframe-buffer-name)

(defun floatframe--available-p ()
  "Return non-nil when posframe can actually display here.
Asks `posframe-workable-p', which knows about TTY child frames: Emacs 29+
merged `tty-child-frames', so a terminal frame can host floats too.  Checking
`display-graphic-p' alone would wrongly disable floats in a terminal."
  (and (fboundp 'posframe-show)
       (if (fboundp 'posframe-workable-p)
           (posframe-workable-p)
         (display-graphic-p))))

(defun floatframe--frame ()
  "Return the live float frame, or nil."
  (let ((name (floatframe--buffer-name)))
    (seq-find (lambda (frame)
                (and (frame-live-p frame)
                     (let ((info (frame-parameter frame 'posframe-buffer)))
                       (and info (equal (car info) name)))))
              (frame-list))))

(defun floatframe--origin (x y window-rows height &optional frame-cols width)
  "Return the (X . Y) origin for a float of HEIGHT rows.
X and Y are the cursor's column and row (0-based) in the window.
WINDOW-ROWS is how many text rows the window has.

Placement: one column right of the cursor, and one ROW off the cursor on
whichever side has more room -- above when there are at least as many rows
above as below, else below.  The result is clamped so the float stays inside
the window (FRAME-COLS / WIDTH are optional, for the horizontal clamp)."
  (let* ((above y)
         (below (max 0 (- window-rows y 1)))
         (go-above (>= above below))
         (side (if go-above :above :below))
         (want-y (if go-above (- y height) (+ y 1)))
         (want-x (if (and frame-cols width)
                     (floatframe--origin-x x frame-cols width)
                   (+ x 1))))
    (setq want-x (+ want-x floatframe-x-offset))
    ;; One explicit row of separation on the side the float landed.
    (setq want-y (floatframe--nudge-y want-y y side))
    (setq want-y (max 0 (min want-y (max 0 (- window-rows height)))))
    (cons want-x want-y)))

(defvar floatframe-separation 1
  "Rows of separation between the cursor row and the float, on its side.")

(defvar floatframe-hsepar 1
  "Columns of separation between the cursor column and the float, on its side.")

(defvar floatframe-x-offset -3
  "Correction applied to the float's final column, in cells.
A TTY child frame is drawn a few columns left of the column Emacs reports for
it, so this compensates.  Adjust after looking at a real session; 0 disables it.")

(defun floatframe--origin-x (x window-cols width)
  "Return the float's left column for cursor column X.
WINDOW-COLS is how many columns the window has, WIDTH the float's own width.
The float goes on whichever side has more room: right when there are at least
as many columns to the right as to the left, else left.  There is then
`floatframe-hsepar' columns of clearance on that side, and the result never
leaves the window."
  (let* ((left x)
         (right (max 0 (- window-cols x 1)))
         (go-right (>= right left))
         (want (if go-right
                   (+ x floatframe-hsepar)
                 (- x width floatframe-hsepar))))
    (max 0 (min want (max 0 (- window-cols width))))))

(defun floatframe--nudge-y (origin-y cursor-y side)
  "Return ORIGIN-Y nudged away from CURSOR-Y by `floatframe-separation'.
On the :above side the float moves up (+), on :below it moves down (-), so the
gap to the cursor row is always that many rows.  Never returns a negative row."
  (if (eq side :above)
      (max 0 (- origin-y floatframe-separation))
    (+ origin-y floatframe-separation)))

(defun floatframe--place (frame x y window-rows height &optional parent-width)
  "Move FRAME to the origin floatframe--origin computes for (X, Y).
PARENT-WIDTH is the width of the frame the float lives in (default: the window's
column count); the float's own width comes from FRAME."
  (let* ((cols (or parent-width (floatframe--row-count-width)))
         (width (frame-width frame))
         (origin (floatframe--origin x y window-rows height cols width)))
    (ignore-errors (set-frame-position frame (car origin) (cdr origin)))
    origin))

(defun floatframe--row-count-width (&optional window)
  "Return how many columns the window WINDOW has."
  (or (and window (window-body-width window))
      (window-body-width (selected-window))
      80))

(defun floatframe--cursor-cell (&optional window)
  "Return (COL . ROW) of point in WINDOW, in cells."
  (let* ((win (or window (selected-window)))
         (posn (posn-at-point (point) win)))
    (if posn
        (cons (car (posn-col-row posn)) (cdr (posn-col-row posn)))
      (cons 0 0))))

(defun floatframe--row-count (&optional window)
  "Return how many text rows WINDOW has."
  (or (and window (window-body-height window))
      (window-body-height (selected-window))
      1))

(defun floatframe--prepare-buffer (text)
  "Return the float buffer containing TEXT in `floatframe-face'."
  (let ((buffer (get-buffer-create (floatframe--buffer-name))))
    (with-current-buffer buffer
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize text 'face floatframe-face))))
    buffer))

(defun floatframe-show (text &optional position)
  "Show TEXT in a float at POSITION (default: point).
Returns the buffer when shown, nil when posframe is unavailable or the frame is
not graphical."
  (when (floatframe--available-p)
    (let ((buffer (floatframe--prepare-buffer text)))
      (apply #'posframe-show buffer
             ;; posframe creates and shows the frame; floatframe then sets the
             ;; origin itself (see floatframe--place), because posframe's
             ;; poshandler caches the position and never moves the frame again.
             :position (or position (point))
             :poshandler (lambda (_info) (cons 0 0))
             floatframe-parameters)
      (let ((frame (floatframe--frame)))
        (when frame
          (let ((cell (floatframe--cursor-cell)))
            (floatframe--place frame (car cell) (cdr cell)
                               (floatframe--row-count) (frame-height frame)
                               (floatframe--row-count-width)))))
      buffer)))

(defun floatframe-visible-p ()
  "Return non-nil when a float for our buffer is currently on screen.
Looks for a live frame whose `posframe-buffer' parameter names our buffer and
which is not hidden.  This is what makes toggling possible."
  (seq-some (lambda (frame)
              (let ((info (frame-parameter frame 'posframe-buffer)))
                (and info
                     (equal (car info) (floatframe--buffer-name))
                     (frame-live-p frame)
                     (eq (frame-parameter frame 'visibility) t))))
            (frame-list)))

(defun floatframe-move (&optional position)
  "Move the visible float to POSITION (default: point).
Does nothing when no float is on screen.

Re-shows the frame rather than calling `posframe-refresh': refresh only resizes
a frame and takes no position, so it never moves one.  `posframe-show' reuses
the existing frame and applies the new :position, and the buffer contents are
left alone, so nothing is re-rendered."
  (let ((frame (floatframe--frame)))
    (when frame
      (let* ((cell (if position
                       (cons (car (posn-col-row (posn-at-point position)))  
                             (cdr (posn-col-row (posn-at-point position))))
                     (floatframe--cursor-cell))))
        (floatframe--place frame (car cell) (cdr cell)
                           (floatframe--row-count) (frame-height frame)
                           (floatframe--row-count-width))))))

(defun floatframe-hide ()
  "Remove the float from the screen.
Deletes the frame rather than hiding it: on a TTY a hidden posframe can still be
drawn, which leaves a stale float that later position updates never fix.  Deleting
also clears posframe's cached position, so the next show starts from scratch."
  (when (fboundp 'posframe-delete)
    (ignore-errors (posframe-delete (floatframe--buffer-name))))
  (when (fboundp 'posframe-hide)
    (ignore-errors (posframe-hide (floatframe--buffer-name)))))

(define-minor-mode floatframe-mode
  "Show floating text at point (thin wrapper over `posframe')."
  :global t
  :lighter ""
  (if floatframe-mode
      (unless (floatframe--available-p)
        (display-warning 'floatframe
                         "posframe is not available; floats are disabled. \
Install the posframe package (use-package installs it from MELPA)."
                         :warning))
    (floatframe-hide)))

(provide 'floatframe)
;;; floatframe.el ends here
