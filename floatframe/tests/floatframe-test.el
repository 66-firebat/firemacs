;;; floatframe-test.el --- floatframe plugin tests -*- lexical-binding: t; -*-
;;
;; floatframe wraps posframe so any plugin can show a styled floating buffer at
;; point without depending on posframe directly.
;;
;; Tested headlessly (posframe's entry points stubbed, since a child frame needs
;; a real graphic display): buffer reuse, text replacement, styling, theming
;; arguments, hiding, and graceful degradation. The actual child-frame rendering
;; is not testable in batch.

;;; Code:

(require 'ert)
(require 'cl-lib)

(defvar floatframe-test--plugin-dir
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name)))))

(defun floatframe-test--load ()
  (load (expand-file-name "floatframe.el" floatframe-test--plugin-dir)
        nil 'nomessage))

(defmacro floatframe-test--with-posframe (&rest body)
  "Run BODY pretending posframe and a graphical display are available.
Batch Emacs has no display, so `floatframe--available-p' must be forced."
  (declare (indent 0))
  `(cl-letf (((symbol-function 'floatframe--available-p) (lambda () t)))
     ,@body))

;; ── Buffer handling ─────────────────────────────────────────────────────────

(ert-deftest floatframe/buffer-name-is-stable ()
  "The float buffer name is fixed, so repeated previews reuse one buffer."
  (floatframe-test--load)
  (should (equal (floatframe--buffer-name) floatframe-buffer-name))
  (should (stringp (floatframe--buffer-name))))

(ert-deftest floatframe/shows-text-in-the-float-buffer ()
  "Showing puts the text in the buffer and displays it."
  (floatframe-test--load)
  (floatframe-test--with-posframe
    (let ((shown nil))
      (cl-letf (((symbol-function 'posframe-show)
                 (lambda (buffer &rest args) (setq shown (cons buffer args)) buffer)))
        (floatframe-show "  α\n ───\n β+x")
        (should shown)
        (should (equal (with-current-buffer (car shown)
                         (buffer-substring-no-properties (point-min) (point-max)))
                       "  α\n ───\n β+x"))))))

(ert-deftest floatframe/text-replaces-previous-content ()
  "A second show replaces the old text instead of appending."
  (floatframe-test--load)
  (floatframe-test--with-posframe
    (cl-letf (((symbol-function 'posframe-show) (lambda (buffer &rest _) buffer)))
      (floatframe-show "first")
      (floatframe-show "second")
      (should (equal (with-current-buffer (floatframe--buffer-name) (buffer-string))
                     "second")))))

;; ── Styling ─────────────────────────────────────────────────────────────────

(ert-deftest floatframe/uses-a-monospace-face ()
  "The float buffer's text carries `floatframe-face', which inherits fixed-pitch.
Grid alignment (utftex box drawing) needs every glyph to have the same width."
  (floatframe-test--load)
  (floatframe-test--with-posframe
    (let (shown-face)
      (cl-letf (((symbol-function 'posframe-show)
                 (lambda (buffer &rest _)
                   (with-current-buffer buffer
                     (setq shown-face (get-text-property (point-min) 'face)))
                   buffer)))
        (floatframe-show "x")
        (should shown-face)
        (should (eq shown-face 'floatframe-face))))))

(ert-deftest floatframe/face-inherits-fixed-pitch ()
  "`floatframe-face' inherits fixed-pitch, so a monospace font is used."
  (floatframe-test--load)
  (should (memq 'fixed-pitch (face-attribute 'floatframe-face :inherit))))

(ert-deftest floatframe/passes-theming-arguments ()
  "Theming arguments reach posframe-show, plus a :position."
  (floatframe-test--load)
  (floatframe-test--with-posframe
    (let (args-seen)
      (cl-letf (((symbol-function 'posframe-show)
                 (lambda (_buffer &rest args) (setq args-seen args) nil)))
        (floatframe-show "x")
        (should (plist-member args-seen :position))
        (should (plist-member args-seen :internal-border-width))))))

;; ── Hiding and availability ─────────────────────────────────────────────────

(ert-deftest floatframe/hide-hides-the-buffer ()
  "Hiding calls posframe-hide on our buffer."
  (floatframe-test--load)
  (let (hidden)
    (cl-letf (((symbol-function 'posframe-hide) (lambda (buffer) (setq hidden buffer))))
      (floatframe-hide)
      (should (equal hidden (floatframe--buffer-name))))))

(ert-deftest floatframe/works-on-a-tty-with-tty-child-frames ()
  "posframe is usable on a TTY when Emacs provides `tty-child-frames'.
Emacs 29+ merged tty child frames, and posframe-workable-p accounts for them.
Checking `display-graphic-p' alone would wrongly disable floats in a terminal."
  (floatframe-test--load)
  (cl-letf (((symbol-function 'posframe-workable-p) (lambda () t))
            ((symbol-function 'posframe-show) (lambda (&rest _) nil)))
    (should (floatframe--available-p))))

(ert-deftest floatframe/unavailable-without-posframe-workable ()
  "Floats are unavailable when posframe itself says it cannot work."
  (floatframe-test--load)
  (cl-letf (((symbol-function 'posframe-workable-p) (lambda () nil))
            ((symbol-function 'posframe-show) (lambda (&rest _) nil)))
    (should-not (floatframe--available-p))))

(ert-deftest floatframe/visible-reports-whether-it-is-showing ()
  "`floatframe-visible-p' tells callers whether a float is on screen.
Toggling needs this: show when hidden, hide when shown."
  (floatframe-test--load)
  ;; Nothing shown yet, or posframe absent.
  (should-not (floatframe-visible-p))
  ;; Simulate posframe's own frame bookkeeping: the frame carries a
  ;; `posframe-buffer' parameter and is visible.
  (cl-letf (((symbol-function 'frame-list)
             (lambda () (list (selected-frame))))
            ((symbol-function 'frame-live-p) (lambda (_f) t))
            ((symbol-function 'frame-parameter)
             (lambda (_f param)
               (cond ((eq param 'posframe-buffer) (cons (floatframe--buffer-name) nil))
                     ((eq param 'visibility) t)))))
    (should (floatframe-visible-p))))

(ert-deftest floatframe/hide-reports-nothing-shown ()
  "After hiding, `floatframe-visible-p' is nil again."
  (floatframe-test--load)
  (let ((showing t))
    (cl-letf (((symbol-function 'frame-list) (lambda () (list (selected-frame))))
              ((symbol-function 'frame-live-p) (lambda (_f) t))
              ((symbol-function 'frame-parameter)
               (lambda (_f param)
                 (cond ((eq param 'posframe-buffer)
                        (and showing (cons (floatframe--buffer-name) nil)))
                       ((eq param 'visibility) showing))))
              ((symbol-function 'posframe-hide)
               (lambda (_buffer) (setq showing nil))))
      (should (floatframe-visible-p))
      (floatframe-hide)
      (should-not (floatframe-visible-p)))))

(ert-deftest floatframe/degrades-when-posframe-is-absent ()
  "Without posframe, showing does nothing and does not signal.
Soft dependency: the config must still load on a bare Emacs."
  (floatframe-test--load)
  (cl-letf (((symbol-function 'floatframe--available-p) (lambda () nil)))
    (should-not (floatframe-show "x"))))

(ert-deftest floatframe/move-is-a-no-op-when-hidden ()
  "Moving a hidden float does nothing."
  (floatframe-test--load)
  (floatframe-test--with-posframe
    (let (shown)
      (cl-letf (((symbol-function 'floatframe-visible-p) (lambda () nil))
                ((symbol-function 'posframe-show)
                 (lambda (&rest _) (setq shown t))))
        (floatframe-move)
        (should-not shown)))))

(ert-deftest floatframe/poshandler-uses-cell-units-on-a-tty ()
  "On a TTY a cell is one unit, so the offsets are row/column counts.
There `:font-height' is 1 and the frame dimensions are rows/columns, not pixels.
Cursor on row 5 of 27 has more room below (21) than above (5), so the float is
placed one row BELOW: its top row is 6.  X is one cell right of column 6."
  (floatframe-test--load)
  (cl-letf (((symbol-function 'window-inside-pixel-edges) (lambda (_w) '(0 0 98 0)))
            ((symbol-function 'window-pixel-edges) (lambda (_w) '(0 0 98 0)))
            ((symbol-function 'window-font-width) (lambda (&optional _w) 1))
            ((symbol-function 'posn-at-point) (lambda (&optional _p _w) 'stub))
            ((symbol-function 'posn-x-y) (lambda (_p) (cons 6 5)))
            ((symbol-function 'posn-object-x-y) (lambda (_p) (cons 0 0)))
            ((symbol-function 'posn-col-row) (lambda (_p) (cons 6 (cdr (posn-x-y _p)))))
            ((symbol-function 'window-body-height) (lambda (&optional _w) 27)))
    (let* ((info (list :position 1 :parent-window (selected-window)
                       :parent-frame-width 98 :parent-frame-height 27
                       :posframe-width 22 :posframe-height 3
                       :font-height 1 :x-pixel-offset 0 :y-pixel-offset 0))
           (pos (floatframe-poshandler info)))
      ;; One cell right of column 6.
      (should (= (car pos) 7))
      ;; One cell ABOVE the cursor row: 5 - 3 = 2.
      (should (= (cdr pos) 6)))))

(ert-deftest floatframe/poshandler-tty-flips-when-no-room-above ()
  "Near the top row there is no room above, so the float goes one row BELOW.
Cursor on row 0 with a 3-row float: above would need row -3, so the float's top
row is the row after the cursor's, 0 + 1 = 1."
  (floatframe-test--load)
  (cl-letf (((symbol-function 'window-inside-pixel-edges) (lambda (_w) '(0 0 98 0)))
            ((symbol-function 'window-pixel-edges) (lambda (_w) '(0 0 98 0)))
            ((symbol-function 'window-font-width) (lambda (&optional _w) 1))
            ((symbol-function 'posn-at-point) (lambda (&optional _p _w) 'stub))
            ((symbol-function 'posn-x-y) (lambda (_p) (cons 6 0)))
            ((symbol-function 'posn-object-x-y) (lambda (_p) (cons 0 0)))
            ((symbol-function 'posn-col-row) (lambda (_p) (cons 6 (cdr (posn-x-y _p)))))
            ((symbol-function 'window-body-height) (lambda (&optional _w) 27)))
    (let* ((info (list :position 1 :parent-window (selected-window)
                       :parent-frame-width 98 :parent-frame-height 27
                       :posframe-width 22 :posframe-height 3
                       :font-height 1 :x-pixel-offset 0 :y-pixel-offset 0))
           (pos (floatframe-poshandler info)))
      (should (= (cdr pos) 1)))))

(ert-deftest floatframe/poshandler-bottom-sits-one-cell-above-the-cursor ()
  "With no room above, a tall float sits below the cursor rather than off-screen.
Cursor on row 2 and a 3-row float would need top row -1, so it flips: the
float's top row becomes the row after the cursor's, 3."
  (floatframe-test--load)
  (cl-letf (((symbol-function 'window-inside-pixel-edges) (lambda (_w) '(0 0 98 0)))
            ((symbol-function 'window-pixel-edges) (lambda (_w) '(0 0 98 0)))
            ((symbol-function 'window-font-width) (lambda (&optional _w) 1))
            ((symbol-function 'posn-at-point) (lambda (&optional _p _w) 'stub))
            ((symbol-function 'posn-x-y) (lambda (_p) (cons 6 2)))
            ((symbol-function 'posn-object-x-y) (lambda (_p) (cons 0 0)))
            ((symbol-function 'posn-col-row) (lambda (_p) (cons 6 (cdr (posn-x-y _p)))))
            ((symbol-function 'window-body-height) (lambda (&optional _w) 27)))
    (let* ((info (list :position 1 :parent-window (selected-window)
                       :parent-frame-width 98 :parent-frame-height 27
                       :posframe-width 22 :posframe-height 3
                       :font-height 1 :x-pixel-offset 0 :y-pixel-offset 0
                       :tab-line-height 0 :header-line-height 0))
           (pos (floatframe-poshandler info)))
      (should (= (car pos) 7))
      (should (= (cdr pos) 3)))))

(ert-deftest floatframe/poshandler-cursor-row-5-tall-float ()
  "Cursor on row 5 of 27: 5 rows above, 21 below, so the float goes BELOW.
The float's top row is the row after the cursor's: 5 + 1 = 6."
  (floatframe-test--load)
  (cl-letf (((symbol-function 'window-inside-pixel-edges) (lambda (_w) '(0 0 98 0)))
            ((symbol-function 'window-pixel-edges) (lambda (_w) '(0 0 98 0)))
            ((symbol-function 'window-font-width) (lambda (&optional _w) 1))
            ((symbol-function 'posn-at-point) (lambda (&optional _p _w) 'stub))
            ((symbol-function 'posn-x-y) (lambda (_p) (cons 6 5)))
            ((symbol-function 'posn-object-x-y) (lambda (_p) (cons 0 0)))
            ((symbol-function 'posn-col-row) (lambda (_p) (cons 6 (cdr (posn-x-y _p)))))
            ((symbol-function 'window-body-height) (lambda (&optional _w) 27)))
    (let* ((info (list :position 1 :parent-window (selected-window)
                       :parent-frame-width 98 :parent-frame-height 27
                       :posframe-width 22 :posframe-height 3
                       :font-height 1 :x-pixel-offset 0 :y-pixel-offset 0
                       :tab-line-height 0 :header-line-height 0))
           (pos (floatframe-poshandler info)))
      (should (= (cdr pos) 6)))))

;; ── Placement rule: compare space above vs below ────────────────────────────
;; The float goes ABOVE when the region above the cursor holds at least as many
;; rows as the float needs; otherwise it goes BELOW.  Either way it is offset by
;; one row so it never covers the cursor's own row.

(ert-deftest floatframe/chooses-above-when-more-space-above ()
  "With ample space above, the float is placed above the cursor."
  (floatframe-test--load)
  (should (eq (floatframe--choose-side 12 20 3) :above)))

(ert-deftest floatframe/chooses-below-when-more-space-below ()
  "Near the top of the window, the float is placed below the cursor."
  (floatframe-test--load)
  (should (eq (floatframe--choose-side 2 20 3) :below)))

(ert-deftest floatframe/chooses-above-on-a-tie ()
  "Equal space above and below resolves to above."
  (floatframe-test--load)
  (should (eq (floatframe--choose-side 10 20 3) :above)))

(ert-deftest floatframe/choose-side-uses-total-window-rows ()
  "Rows below the cursor = total rows - cursor row - 1 (the cursor's own row).
With 20 rows and the cursor on row 12: 19 rows above, 7 below, so above wins
even though a tall float would also fit below."
  (floatframe-test--load)
  (should (eq (floatframe--choose-side 12 20 5) :above))
  ;; 15 rows, cursor on row 12: 12 above, 2 below -> above.
  (should (eq (floatframe--choose-side 12 15 3) :above))
  ;; 6 rows, cursor on row 4: 4 above, 1 below -> above.
  (should (eq (floatframe--choose-side 4 6 3) :above)))

(ert-deftest floatframe/hide-deletes-the-frame ()
  "Hiding DELETES the frame, it does not merely make it invisible.
On a TTY a hidden posframe can still be drawn, leaving a stale float on screen
that no later position update fixes.  Deleting removes it for certain, and also
clears posframe's cached position so the next show starts clean."
  (floatframe-test--load)
  (let (deleted)
    (cl-letf (((symbol-function 'posframe-delete)
               (lambda (buffer) (setq deleted buffer))))
      (floatframe-hide)
      (should (equal deleted (floatframe--buffer-name))))))

;; ── Manual origin: compute (X . Y) and set it with set-frame-position ───────
;; posframe's poshandler path caches a position per frame and on a TTY that
;; cache goes stale, so the frame never actually moves.  floatframe therefore
;; owns the geometry: it computes the origin itself and calls
;; `set-frame-position' directly, which always takes effect.

(ert-deftest floatframe/origin-puts-float-one-cell-right-of-the-cursor ()
  "X is one column right of the cursor's column."
  (floatframe-test--load)
  (should (= (car (floatframe--origin 16 10 25 3)) 17)))

(ert-deftest floatframe/origin-goes-below-when-more-room-below ()
  "Cursor row 10 of 25: 10 above, 14 below, so the float starts at row 11.
Its bottom is therefore row 10 + height, one row clear of the cursor."
  (floatframe-test--load)
  (should (= (cdr (floatframe--origin 16 10 25 3)) 11)))

(ert-deftest floatframe/origin-goes-above-when-more-room-above ()
  "Cursor row 20 of 25: 20 above, 4 below, so the float sits ABOVE.
Its top is row 20 - height, putting its bottom at row 19, one row clear."
  (floatframe-test--load)
  (should (= (cdr (floatframe--origin 16 20 25 3)) 17)))

(ert-deftest floatframe/origin-clamps-at-the-bottom-edge ()
  "Never place the float past the last row of the window."
  (floatframe-test--load)
  (let ((y (cdr (floatframe--origin 0 23 25 3))))
    (should (<= (+ y 3) 25))))

(ert-deftest floatframe/origin-clamps-at-the-left-edge ()
  "Never place the float past the right edge.
Here FRAME-COLS is the parent width and WIDTH the float's own width; passing
the frame's own width for both would collapse x to 0."
  (floatframe-test--load)
  (let ((x (car (floatframe--origin 95 10 25 3 98 22))))
    (should (= x (- 98 22))))
  ;; A float narrower than the frame keeps its normal one-column offset.
  (should (= (car (floatframe--origin 29 10 25 3 98 22)) 30)))

(ert-deftest floatframe/move-calls-set-frame-position ()
  "Moving sets the frame origin directly, not through posframe's poshandler."
  (floatframe-test--load)
  (floatframe-test--with-posframe
    (let (position-called)
      (cl-letf (((symbol-function 'floatframe-visible-p) (lambda () t))
                ((symbol-function 'floatframe--frame)
                 (lambda () 'fake-frame))
                ((symbol-function 'floatframe--origin)
                 (lambda (&rest _) (cons 5 6)))
                ((symbol-function 'frame-height) (lambda (&optional _f) 3))
                ((symbol-function 'frame-width) (lambda (&optional _f) 22))
                ((symbol-function 'window-body-height) (lambda (&optional _w) 25))
                ((symbol-function 'set-frame-position)
                 (lambda (_f x y) (setq position-called (cons x y)))))
        (floatframe-move)
        (should (equal position-called '(5 . 6)))))))

(provide 'floatframe-test)
;;; floatframe-test.el ends here
