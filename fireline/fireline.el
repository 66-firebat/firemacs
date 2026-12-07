;;; fireline.el --- custom bottom bar (modeline) -*- lexical-binding: t; -*-
;;
;; A one-line bottom bar in the lualine style:
;;
;;     󰄰  1:1  main : f7f7e27
;;
;;   thumb     fireline's own scroll-thumb icon (`fireline-scroll-thumb-icon'):
;;             nine 8-band Nerd Font glyphs tracking point's buffer position
;;   position  LINE:COLUMN of point
;;   git       BRANCH : SHORT-COMMIT of the buffer's repo, or `fireline-no-git-icon'
;;
;; The pure functions (`fireline-git-info', `fireline-position-string',
;; `fireline-scroll-thumb-icon', `fireline-bar-string') carry the logic and are tested in
;; fireline/tests/.  `fireline-mode-line' is the `mode-line-format' entry that uses them.
;; No key bindings live here; bindings go in keybinds.el.

(require 'subr-x)

(defgroup fireline nil
  "A custom bottom bar."
  :group 'mode-line)

(defcustom fireline-no-git-icon "∅"
  "Shown in the git slot when the buffer is not inside a git repository."
  :type 'string
  :group 'fireline)

(defvar fireline--git-cache (make-hash-table :test 'equal)
  "Cache of git info, keyed by directory.  Value is the info string, or `none'.")

(defun fireline-invalidate-git-cache (&optional directory)
  "Forget cached git info for DIRECTORY, or for all directories when nil."
  (if directory
      (remhash (file-name-as-directory (expand-file-name directory)) fireline--git-cache)
    (clrhash fireline--git-cache)))

(defun fireline--run-git (directory &rest args)
  "Run git with ARGS in DIRECTORY, returning trimmed stdout, or nil on failure."
  (let ((default-directory (file-name-as-directory directory)))
    (with-temp-buffer
      (when (zerop (apply #'call-process "git" nil t nil args))
        (string-trim (buffer-string))))))

(defun fireline-git-info (directory)
  "Return `BRANCH : SHORTHASH' for the repo containing DIRECTORY, or nil.
The result is cached per directory, so the mode line never runs git on redisplay."
  (let* ((key (file-name-as-directory (expand-file-name directory)))
         (cached (gethash key fireline--git-cache 'missing)))
    (if (not (eq cached 'missing))
        (unless (eq cached 'none) cached)
      (let* ((branch (fireline--run-git key "rev-parse" "--abbrev-ref" "HEAD"))
             (hash   (and branch (fireline--run-git key "rev-parse" "--short" "HEAD")))
             (info   (and branch hash (not (string-empty-p branch))
                          (format "%s : %s" branch hash))))
        (puthash key (or info 'none) fireline--git-cache)
        info))))

(defun fireline-position-string ()
  "Return the point position as LINE:COLUMN (1-based), each right-aligned.
A hardcoded space is prepended to each number, and each is at least 3 characters
wide, so the bar keeps a stable shape (e.g. `   1:   1', ` 2774:   5').  Wider
numbers are not truncated."
  (format " %3d: %3d" (line-number-at-pos) (1+ (current-column))))

(defun fireline-scroll-thumb-icon ()
  "Return the scroll-thumb glyph for point's position in the buffer.
Uses Nerd Font Material Design `circle-slice_1' through `circle-slice_8'
(U+F0A9E..U+F0AA5), one per eighth of the buffer, each exactly one cell wide.
Written as codepoints, never pasted characters, so they cannot be corrupted in
transit.  fireline owns this (statuscolumn's gutter thumb was replaced by a
minor-mode glyph)."
  (let* ((total (max 1 (1- (point-max))))
         (pct (min 1.0 (/ (float (1- (point))) total)))
         (band (min 7 (floor (* 8 pct)))))
    (string (+ #xF0A9E band))))

;; Glyphs are written as codepoints (not pasted characters) so they cannot be
;; corrupted in transit.  They match nvim/lua/plugins/lualine.lua exactly.
(defconst fireline-cap-start (string #xe0b4)
  "Start cap of the orange block (lualine `cap_glyph_start', U+E0B4).")
(defconst fireline-cap-end (string #xe0b0)
  "End cap of the orange block (lualine `cap_glyph_end', U+E0B0).")
(defconst fireline-divider (string #xe0bb)
  "Thin divider drawn after the LINE:COL position (lualine `location', U+E0BB).")
(defconst fireline-block-fill (string #x2588)
  "Full block (U+2588) that fills the orange block up to the end cap.
Drawn #ff4400 on #2b2b2b (matching the end cap), so the fill runs solid from
the last character (e.g. the commit hash) straight into the end cap with no gap.")

(defconst fireline-orange "#ff4400" "Accent / block background.")
(defconst fireline-dark "#2b2b2b" "Dark background / text on the block.")

(defun fireline--face (fg bg &optional bold)
  "Return a face plist with FG and BG, bold when BOLD."
  (append (list :foreground fg :background bg)
          (and bold (list :weight 'bold))))

(defun fireline-bar-string ()
  "Return the whole bar in the lualine layout.

  A  thumb                       orange on dark, bold
  B  cap LINE:COL divider BRANCH : HASH   dark on orange, caps invert
  "
  (let* ((dir (or (and buffer-file-name (file-name-directory buffer-file-name))
                  default-directory))
         (git (or (fireline-git-info dir) fireline-no-git-icon))
         (thumb (propertize (fireline-scroll-thumb-icon)
                            'face (fireline--face fireline-orange fireline-dark t)))
         (start (propertize fireline-cap-start
                            'face (fireline--face fireline-dark fireline-orange t)))
         (block (propertize (concat (fireline-position-string) " " fireline-divider
                                    " " git)
                            'face (fireline--face fireline-dark fireline-orange t)))
         (fill  (propertize fireline-block-fill
                            'face (fireline--face fireline-orange fireline-dark t)))
         (end   (propertize fireline-cap-end
                            'face (fireline--face fireline-orange fireline-dark t))))
    ;; One leading space, then the thumb, one space, then the orange block.
    (fireline--base-cells (concat " " thumb " " start block fill end))))

(defun fireline--base-cells (bar)
  "Give every cell of BAR the dark base, then keep each segment's own face on top.
The stock mode-line face is unspecified, so an un-faced cell shows the theme's light
grey.  Step 1 covers the whole bar with #2b2b2b.  Step 2 leaves the glyph segments
(which already carry their own faces) as they are, so they draw over the base."
  (let ((base (copy-sequence bar)))
    ;; Step 1: the base, over every cell, as one plist.
    (add-text-properties 0 (length base)
                         (list 'face (list :background fireline-dark
                                           :foreground fireline-orange))
                         base)
    ;; Step 2: re-lay each segment's own face where BAR had one.
    (let ((pos 0) (len (length bar)))
      (while (< pos len)
        (let* ((next (or (next-single-property-change pos 'face bar) len))
               (face (get-text-property pos 'face bar)))
          (when face (put-text-property pos next 'face face base))
          (setq pos next))))
    base))

(defun fireline-mode-line ()
  "The `mode-line-format' entry for the bar.  Evaluated on each redisplay."
  (fireline-bar-string))

;;;###autoload
(defun fireline-enable ()
  "Make the fireline bar the mode line in every buffer.
Replaces the stock `mode-line-format' with the single fireline entry, and paints
the mode-line faces #2b2b2b so the area past the text is dark, not the stock grey."
  (setq-default mode-line-format '((:eval (fireline-mode-line))))
  (dolist (face '(mode-line mode-line-active mode-line-inactive))
    (set-face-attribute face nil :background fireline-dark :box nil)))

(fireline-enable)

(provide 'fireline)
;;; fireline.el ends here
