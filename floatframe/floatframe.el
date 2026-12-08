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
             :position (or position (point))
             floatframe-parameters)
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
  "Move the visible float to POSITION (default: point) without re-showing it.
Does nothing when no float is on screen.  Cheaper than `floatframe-show': the
buffer contents are untouched, only the frame is repositioned."
  (when (floatframe-visible-p)
    (ignore-errors
      (posframe-refresh (floatframe--buffer-name) :position (or position (point))))))

(defun floatframe-hide ()
  "Hide the float, if it is showing."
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
