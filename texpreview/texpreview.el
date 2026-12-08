;;; texpreview.el --- render LaTeX math as text with utftex -*- lexical-binding: t; -*-
;;
;; Shows the math at point as plain UTF-8 text in a child frame.
;;
;; The rendering is done by `utftex' from libtexprintf (packaged locally in
;; nixos-dotfiles/pkgs/libtexprintf.nix, because it is not in nixpkgs). It does
;; NOT run LaTeX: it has its own parser for a subset of math syntax and lays the
;; result out on a character grid, using Unicode box-drawing characters for
;; fraction bars and roots, larger pieces for sums and integrals, and Unicode
;; symbols for things like \nabla and \alpha.
;;
;; Pipeline:
;;   1. `texmathp' (AUCTeX) says whether point is in math, and where it starts.
;;   2. The source between the delimiters is handed to `utftex' as one argument.
;;   3. The returned text is shown in a child frame by the floatframe plugin.
;;
;; No TeX distribution, dvipng or images are involved. The tradeoff is that your
;; own \newcommand macros and less common packages are not understood, and that
;; alignment depends on the display font carrying the glyphs at a consistent
;; monospace width.
;;
;; No key bindings live here; bindings go in keybinds.el.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defgroup texpreview nil
  "Preview LaTeX math as text."
  :group 'text)

(defcustom texpreview-utftex-program nil
  "Program used to render math, `utftex' from libtexprintf.
When nil, the program is looked up on `exec-path' at call time, so it is also
found when it is installed after this file is loaded."
  :type '(choice (const :tag "Find on exec-path" nil) string))

(defun texpreview--program ()
  "Return the utftex executable to run.
Resolved at call time so a later install (or a PATH change) is picked up."
  (or texpreview-utftex-program
      (executable-find "utftex")
      "utftex"))

(defcustom texpreview-timeout 2
  "Seconds to wait for the renderer before giving up.
A stuck renderer must never block the editor."
  :type 'number)

(defcustom texpreview-display-function #'texpreview--display-floatframe
  "Function that shows the rendered text.
Called with the rendered string.  The default hands it to the floatframe
plugin (posframe), which silently does nothing when posframe is unavailable."
  :type 'function)

;; ── Locating the math region ────────────────────────────────────────────────

(defconst texpreview--math-environments
  '("math" "displaymath" "equation" "equation*" "align" "align*"
    "gather" "gather*" "multline" "multline*" "eqnarray" "eqnarray*"
    "array" "matrix" "pmatrix" "bmatrix" "vmatrix" "cases")
  "Environments whose contents are math.")

(defun texpreview--ensure-texmathp ()
  "Load AUCTeX's `texmathp' when it can be found, for math detection.
Optional: without it, `texpreview--in-math-p' falls back to a delimiter scan."
  (unless (fboundp 'texmathp)
    (ignore-errors (require 'texmathp nil t))))

(defun texpreview--in-math-p ()
  "Return non-nil when point is inside LaTeX math.
Uses AUCTeX's `texmathp' when available, else a simple delimiter scan."
  (texpreview--ensure-texmathp)
  (if (fboundp 'texmathp)
      (and (texmathp) t)
    (save-excursion
      (let ((count 0))
        (goto-char (point-min))
        (while (search-forward "$" nil t)
          (unless (bolp) (setq count (1+ count))))
        (and (= 1 (% (if (looking-at "\\$") (1+ count) count) 2)) t)))))

(defun texpreview--last-before (string)
  "Return the position just AFTER the last occurrence of STRING before point.
Nil when STRING does not occur before point."
  (save-excursion
    (when (search-backward string nil t)
      (match-end 0))))

(defun texpreview--next-after (string)
  "Return the position just after the next occurrence of STRING at/after point.
Nil when there is none."
  (save-excursion
    (when (search-forward string nil t)
      (match-end 0))))

(defun texpreview--pair (open close)
  "Return (BEG . END) for the OPEN/CLOSE math pair around point, or nil.
BEG is just after OPEN, END is the start of CLOSE.  Returns nil when the
candidate pair is not really closed around point: a CLOSE must not appear
between the opening delimiter and point, and OPEN must not appear between
point and the closing delimiter.  This is what keeps a closed \\[...\\] block
earlier in the buffer from being mistaken for the math around point."
  (let* ((open-pos (texpreview--last-before open))
         (close-pos (texpreview--next-after close)))
    (when (and open-pos close-pos (< open-pos close-pos)
               ;; No premature close between the opening delimiter and point.
               (not (save-excursion
                      (goto-char open-pos)
                      (search-forward close (1- close-pos) t)))
               ;; No nested open between point and the closing delimiter.
               (not (save-excursion
                      (goto-char open-pos)
                      (search-forward open (1- close-pos) t))))
      (cons open-pos (- close-pos (length close))))))

(defun texpreview--delimiter-bounds ()
  "Return (BEG . END) of the math source around point, delimiters excluded.
Chooses the INNERMOST pair whose delimiters actually surround point, so a
display block that closed earlier in the buffer cannot be picked up instead."
  (or (texpreview--pair "\\(" "\\)")
      (texpreview--pair "\\[" "\\]")
      (texpreview--pair "$" "$")))

(defun texpreview--strip-delimiters (text)
  "Remove one layer of math delimiters from TEXT."
  (let ((s (string-trim text)))
    (cond
     ((and (string-prefix-p "\\[" s) (string-suffix-p "\\]" s))
      (substring s 2 -2))
     ((and (string-prefix-p "\\(" s) (string-suffix-p "\\)" s))
      (substring s 2 -2))
     ((and (string-prefix-p "$" s) (string-suffix-p "$" s) (> (length s) 2))
      (substring s 1 -1))
     (t s))))

(defun texpreview--math-at-point ()
  "Return the TeX source of the math around point, without delimiters.
Returns nil when point is not in math or the region cannot be found."
  (when (texpreview--in-math-p)
    (when-let* ((bounds (texpreview--delimiter-bounds)))
      (let ((text (buffer-substring-no-properties (car bounds) (cdr bounds))))
        (unless (string-blank-p text)
          (texpreview--strip-delimiters text))))))

;; ── Running utftex ──────────────────────────────────────────────────────────

(defun texpreview--utftex-command (source)
  "Return the process spec for rendering SOURCE.
The car is the program, the cdr the argument list: `exec' plus arguments, so
no shell ever sees the TeX source and backslashes survive intact."
  (cons (texpreview--program) (list source)))

(defun texpreview--run-utftex (source)
  "Render SOURCE with utftex and return the text, or nil on failure.
utftex writes errors to stderr and exits non-zero; a failed render yields nil
rather than a partial equation, and nothing is shown to the user."
  (when (and source (not (string-blank-p source)))
    (let* ((spec (texpreview--utftex-command source))
           (buffer (generate-new-buffer " *texpreview*"))
           (err-file (make-temp-file "texpreview-err"))
           status)
      (unwind-protect
          (progn
            (setq status
                  (condition-case nil
                      (apply #'call-process (car spec) nil buffer nil
                             (append (cdr spec) nil))
                    (error nil)))
            (when (and (integerp status) (zerop status))
              (let ((out (with-current-buffer buffer
                           (buffer-substring-no-properties (point-min) (point-max)))))
                (unless (string-blank-p out)
                  (string-trim-right out)))))
        (kill-buffer buffer)
        (ignore-errors (delete-file err-file))))))

;; ── Displaying the result ───────────────────────────────────────────────────

(defun texpreview--display-floatframe (rendered)
  "Show RENDERED in a floating frame at point.
Goes through the floatframe plugin, which owns the posframe dependency, the
fixed-pitch face (grid alignment needs it) and the buffer reuse.  Quietly does
nothing when posframe is unavailable."
  (when (fboundp 'floatframe-show)
    (floatframe-show rendered)))

;; ── Entry point ─────────────────────────────────────────────────────────────

;; ── Hover mode ──────────────────────────────────────────────────────────────
;; Modelled on snacks.image.doc in the nvim config: a cursor-move hook re-runs
;; on every move, shows the math under point, reuses the float when the math is
;; unchanged (just moving it), and hides it when point leaves math.
;;
;; The nvim version goes to some length to stay cheap on the hot path (a Lua
;; upvalue instead of vim.g, and detaching the autocmd entirely when off); the
;; same ideas apply here: a plain defvar for the last source, no echo-area
;; chatter, and no work at all when the mode is off.

(defvar texpreview-hover-mode)

(defvar texpreview--hover-last nil
  "Source of the math currently shown by hover mode, or nil.
Used to skip re-rendering when the cursor moves within the same expression.")

(defun texpreview--hover-update ()
  "Show, move or hide the preview according to the math under point."
  (let ((source (texpreview--math-at-point)))
    (cond
     ;; Not on math: hide whatever is showing.
     ((not source)
      (when (texpreview--showing-p)
        (when (fboundp 'floatframe-hide) (floatframe-hide)))
      (setq texpreview--hover-last nil))
     ;; Same math as last time: just move the float to follow point.
     ((and (texpreview--showing-p) (equal source texpreview--hover-last))
      (when (fboundp 'floatframe-move) (floatframe-move)))
     ;; New math: render and show.  Quiet on failure -- hover runs on every
     ;; move and must never spam the echo area.
     (t
      (setq texpreview--hover-last source)
      (let ((rendered (texpreview--run-utftex source)))
        (cond
         (rendered
          (funcall texpreview-display-function rendered))
         (t
          (when (fboundp 'floatframe-hide) (floatframe-hide))
          (setq texpreview--hover-last nil))))))))

(defun texpreview--hover-post-command ()
  "`post-command-hook' entry for hover mode.
Skips the minibuffer and non-graphical frames, matching floatframe's own
availability rule."
  (when (and texpreview-hover-mode
             (not (minibufferp))
             (fboundp 'floatframe-visible-p))
    (texpreview--hover-update)))

(define-minor-mode texpreview-hover-mode
  "Show the math the cursor is inside, updating as it moves.
Bound to C-c C-p m: turning it on is how you enable the math viewer.  While on,
each command checks whether point is inside a properly delimited math string
and shows its render; moving into prose hides the float.  Nothing is shown when
point is not in math, and nothing is reported in the echo area either, since
this runs on every command."
  :global t
  :lighter " MathPrev"
  (if texpreview-hover-mode
      (progn
        (add-hook 'post-command-hook #'texpreview--hover-post-command)
        (texpreview--hover-update))
    (remove-hook 'post-command-hook #'texpreview--hover-post-command)
    (setq texpreview--hover-last nil)
    (when (fboundp 'floatframe-hide) (floatframe-hide))))

(defun texpreview--showing-p ()
  "Return non-nil when a preview float is currently on screen."
  (and (fboundp 'floatframe-visible-p) (floatframe-visible-p)))

(defun texpreview-at-point ()
  "Show (or hide) the preview for the math at point, once.
One-shot companion to `texpreview-hover-mode', which is what C-c C-p m runs.
Prefer the mode: this only looks at point when called."
  (interactive)
  (if (texpreview--showing-p)
      (progn
        (when (fboundp 'floatframe-hide) (floatframe-hide))
        (message "texpreview hidden"))
    (let ((source (texpreview--math-at-point)))
      (if (not source)
          (message "No math at point")
        (let ((rendered (texpreview--run-utftex source)))
          (if (not rendered)
              (message "utftex could not render this expression")
            (funcall texpreview-display-function rendered)))))))

(provide 'texpreview)
;;; texpreview.el ends here
