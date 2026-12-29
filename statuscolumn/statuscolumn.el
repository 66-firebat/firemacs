;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  statuscolumn.el — Permanent letter jump labels in the statuscolumn
;;
;;  DESIGN:
;;    sc--init runs on EVERY post-command, deleting all overlays and
;;    creating fresh ones for every visible line.  No flicker because
;;    redisplay happens between commands, not within them — the
;;    delete+create is atomic from the user's perspective.
;;
;;    No overlay-reuse logic, no position-containment lookups, no
;;    conditional fast-paths.  Every command gets a clean slate.
;; =============================================================================

;; Dependency: vai supplies the squared label glyphs.  Soft-require it so the
;; gutter still renders (with plain ASCII labels) if vai is missing.
(require 'cl-lib)
(require 'subr-x)
(unless (require 'vai nil t)
  (display-warning 'statuscolumn
                   "vai.el is not installed; statuscolumn labels stay plain ASCII.
Install it (vai/vai.el) and reload statuscolumn."
                   :warning))

(defun sc--encircle (string)
  "Return STRING with lowercase letters squared, or plain when vai is absent."
  (if (fboundp 'vai-encircle-string)
      (vai-encircle-string string)
    string))

(defface sc-label-face '((t (:foreground "#8C8C8C" :background "#2b2b2b")))
  "Face for jump labels on non-current lines.")
(defface sc-current-face '((t (:foreground "#ff4400" :background "#2b2b2b")))
  "Face for absolute line number on current line.")
(defface sc-sep '((t (:foreground "#444444")))
  "Face for ┃ separator.")
(defface sc-bump '((t (:foreground "#ff4400" :weight bold)))
  "Face for ┣ separator on current line.")
(defface sc-wrap-icon '((t (:foreground "#ff4400" :background "#2b2b2b")))
  "Face for blank pad on wrapped CURRENT-line continuation lines.")
(defface sc-wrap-icon-dim '((t (:foreground "#ff4400" :background "#2b2b2b")))
  "Face for blank pad on wrapped NON-CURRENT continuation lines.")
;; ═════════════════════════════════════════════════════════════════════════════
;;  Helpers
;; ═════════════════════════════════════════════════════════════════════════════

(defconst sc--punct-labels
  (mapcar #'string '(?. ?\, ?@ ?! ?# ?$ ?% ?^ ?& ?* ?\( ?\) ?- ?+ ?= ?\[ ?\] ?{ ?} ?: ?\; ?< ?> ?? ?/ ?~))
  "Punctuation labels used after a-z for faster single-key jumping.")

(defun sc--index-label (n)
  "Return the RAW label for 0-based N, without padding.
0=a, 25=z, 26=., ..., 51=~, then two-letter overflow 52=aa, 53=ab, ...,
727=zz, then three-letter 728=aaa and so on.  Labels are letters-only once
the overflow begins, so a label never mixes punctuation with letters.
Use `sc--label-pad' for the fixed-width form the gutter displays."
  (cond
   ;; a-z
   ((< n 26)
    (string (+ ?a n)))
   ;; punctuation
   ((< (- n 26) (length sc--punct-labels))
    (nth (- n 26) sc--punct-labels))
   ;; overflow: two-letter base-26, then three-letter, etc.
   (t
    (let ((remaining (- n 26 (length sc--punct-labels))))
      (if (< remaining 676)
          (concat (string (+ ?a (/ remaining 26)))
                  (string (+ ?a (% remaining 26))))
        ;; Three letters and beyond: r (0 == aaa) written in base 26.
        (let* ((r (- remaining 676))
               (width 3))
          ;; Grow the width until r fits in that many letters.
          (while (>= r (expt 26 width)) (setq width (1+ width)))
          (let ((chars nil))
            (dotimes (_ width)
              (push (+ ?a (% r 26)) chars)
              (setq r (/ r 26)))
            (apply #'string chars))))))))

(defun sc--label-pad (label)
  "Return LABEL padded to the fixed 2-cell gutter width.
This is the ONLY place the label width is decided; callers store and render
the result as-is.  Padding is measured in display width, so a squared glyph
(1 cell, several bytes) is handled correctly."
  (let ((pad (- 2 (string-width label))))
    (if (> pad 0) (concat label (make-string pad ?\s)) label)))

(defun sc--make-pairs (positions)
  "Pair each position in POSITIONS with its padded label, in order."
  (let ((i 0))
    (mapcar (lambda (p)
              (prog1 (cons (sc--label-pad (sc--index-label i)) p)
                (cl-incf i)))
            positions)))

;; ── Minor-mode indicator ──────────────────────────────────────────
;; The old scrollbar-thumb (slice) icon is gone.  The current line's glyph slot
;; now shows an indicator for the highest-priority active minor mode, or a
;; fallback glyph.  HAND-EDIT THE CODEPOINTS BELOW to swap in real Nerd Font
;; glyphs.  Each must stay ONE cell wide (a test enforces this) and distinct.
;; Priority is POSITION: earlier in the list = higher priority.

(defconst sc--minor-mode-icons
  ;; (MODE RANK . CODEPOINT).  LOWER RANK = HIGHER PRIORITY.  Ties in RANK are
  ;; broken alphabetically by mode name.  HAND-EDIT the codepoints below.
  '((ghostel-emacs-mode  1 . #xF14C)
    (ghostel-char-mode   2 . #xF09A3)
    (ghostel-comint-mode 3 . #xF0002)
    (ghostel-line-mode   4 . #xF0003)
    (rectangle-mark-mode 5 . #xF0004))
  "Minor-mode -> (RANK . GLYPH-CODEPOINT) map for the statuscolumn indicator.
Lower RANK wins; equal RANK is broken alphabetically by mode name.  Only these
modes are mapped; anything else falls back to `sc--minor-mode-fallback'.")

(defconst sc--minor-mode-fallback #xF14B
  "Glyph codepoint shown when no mapped minor mode is active.
HAND-EDIT this to swap in a real Nerd Font glyph (must be one cell wide).")

(defun sc--minor-mode-rank-tiebreak (modes)
  "Return the winning mode among MODES, breaking equal ranks alphabetically.
MODES is a list of mode symbols from `sc--minor-mode-icons'.  The winner is the
one with the lowest RANK; when several share that RANK the alphabetically first
mode name wins, so the result never depends on `minor-mode-list' ordering."
  (when-let* ((ranked (cl-loop for mode in modes
                               for entry = (assq mode sc--minor-mode-icons)
                               when entry collect (cons (nth 1 entry) mode)))
              (best (apply #'min (mapcar #'car ranked))))
    (car (sort (mapcar #'cdr (cl-remove-if-not (lambda (r) (= (car r) best)) ranked))
               (lambda (a b) (string< (symbol-name a) (symbol-name b)))))))

(defconst sc--ghostel-input-mode-alist
  '((char  . ghostel-char-mode)
    (emacs . ghostel-emacs-mode)
    (line  . ghostel-line-mode))
  "Ghostel input-mode symbol -> the mode symbol used in `sc--minor-mode-icons'.
Ghostel does NOT use boolean minor-mode variables for these: it keeps a single
`ghostel--input-mode' value (\='semi-char, \='char, \='copy, \='emacs, \='line) and
exposes the switches as commands.  A plain `boundp' test would therefore never
see them, so they are translated here before the map lookup.")

(defun sc--minor-mode-active-p (mode)
  "Return non-nil when MODE should count as active in the current buffer.
Handles ghostel's `ghostel--input-mode' indirection and ordinary minor-mode
flag variables alike."
  (or (and (boundp 'ghostel--input-mode)
           (eq (cdr (assq ghostel--input-mode sc--ghostel-input-mode-alist)) mode))
      ;; Ordinary minor-mode flag: a bound VARIABLE holding non-nil.  Real minor
      ;; modes are both fbound and bound, so the flag check must not exclude
      ;; functions.
      (and (boundp mode) (symbol-value mode) t)))

(defun sc--minor-mode-glyph ()
  "Return the glyph for the highest-priority active minor mode.
Uses `sc--minor-mode-icons' (lower RANK wins) against the current buffer's
modes; falls back to `sc--minor-mode-fallback' when nothing matches.
Ghostel input modes are resolved through `sc--ghostel-input-mode-alist'."
  (let* ((active (cl-loop for entry in sc--minor-mode-icons
                          for mode = (car entry)
                          when (sc--minor-mode-active-p mode) collect mode))
         (winner (and active (sc--minor-mode-rank-tiebreak active))))
    (string (or (cddr (assq winner sc--minor-mode-icons))
                sc--minor-mode-fallback))))

;; ── Bookmark icon slot ──────────────────────────────────────────────
;; The old mark subsystem (marks a-zA-Z, a `?' stub) is removed.  The slot
;; left of the label/icon now shows a BOOKMARK indicator: the bookmarks plugin
;; (bookmarks/bookmarks.el) maps this buffer's bookmarks to lines, and
;; `sc--bookmark-glyph' asks it for the glyph on a line.  No bookmark -> blank.

(defun sc--bookmark-glyph (pos)
  "Return the bookmark glyph for the line at POS, or nil when unbookmarked.
Delegates to the bookmarks plugin; nil while that plugin is not loaded."
  (when (fboundp 'bookmarks-line-glyph)
    (let* ((line (line-number-at-pos pos))
           (map (bookmarks--line-bookmarks (current-buffer))))
      (bookmarks-line-glyph (gethash line map 0)))))

(defun sc--current-str (&optional bookmark)
  "Prefix for the current line: sp + sp + (BOOKMARK or sp) + icon + sp + ┃ + sp.
BOOKMARK is the bookmark icon glyph (see `sc--bookmark-glyph'), or nil for a
blank slot.  ICON is the minor-mode indicator (see `sc--minor-mode-glyph')."
  (let ((icon (sc--minor-mode-glyph)))
    (concat (propertize (if bookmark " " "  ") 'face 'sc-current-face)
            (if bookmark
                (concat (propertize bookmark 'face 'sc-current-face)
                        (propertize " " 'face 'sc-current-face))
              (propertize " " 'face 'sc-current-face))
            (propertize icon 'face 'sc-current-face)
            (propertize " " 'face 'sc-current-face)
            (propertize "┣ " 'face 'sc-bump))))

(defun sc--lab-str (label &optional bookmark)
  "Prefix: sp + sp + (BOOKMARK or sp) + label + │ + sp.  7 cells.
BOOKMARK is the bookmark icon glyph (see `sc--bookmark-glyph'), or nil for a
blank slot.  The label is squared for display only (sc--encircle), so a glyph
occupies 1 cell like the ASCII letter it replaces.  LABEL is already padded to
two cells by `sc--label-pad', so it is rendered exactly as given -- that padding
IS the spacing before the separator, so no extra gap cell is added.
The gap between the bookmark slot and the label was removed, so the bookmark
glyph abuts the label."
  (let ((glyph (sc--encircle label)))
    (concat (propertize (if bookmark " " "  ") 'face 'sc-label-face)
            (if bookmark
                (concat (propertize bookmark 'face 'sc-label-face)
                        (propertize " " 'face 'sc-label-face))
              (propertize " " 'face 'sc-label-face))
            (propertize glyph 'face 'sc-label-face)
            (propertize "│ " 'face 'sc-sep))))

(defun sc--sep-str ()
  "Wrap prefix for non-current continuation lines — │.  7 chars."
  (concat (propertize "    " 'face 'sc-sep)
          (propertize " " 'face 'sc-wrap-icon-dim)
          (propertize "│ " 'face 'sc-sep)))

(defun sc--bump-str ()
  "Wrap prefix for current continuation lines — ┣.  7 chars."
  (concat (propertize "    " 'face 'sc-bump)
          (propertize " " 'face 'sc-wrap-icon)
          (propertize "┣ " 'face 'sc-bump)))

(defun sc--make-ov (pos)
  "Create overlay covering the full logical line at POS."
  (let ((end (save-excursion
               (goto-char pos)
               (forward-line 1) (point))))
    (when (<= end pos) (setq end (min (1+ pos) (point-max))))
    (make-overlay pos end)))

;; ═════════════════════════════════════════════════════════════════════════════
;;  State
;; ═════════════════════════════════════════════════════════════════════════════

(defvar-local sc--ovs nil
  "List of all statuscolumn overlays.")
(defvar-local sc--pairs nil
  "List of (label . bol) pairs for jump labels.")
(defvar-local sc--last-bol nil
  "BOL at last check, for cursor-movement detection.")
(defvar-local sc--last-ws nil
  "window-start at last check, for scroll detection.")
(defvar-local sc--last-tick nil
  "buffer-chars-modified-tick at last check, for edit detection.")

;; ═════════════════════════════════════════════════════════════════════════════
;;  Init — delete all overlays, create fresh for every visible line
;; ═════════════════════════════════════════════════════════════════════════════

(defun sc--row-fully-visible-p (pos win)
  "Return non-nil when the display row containing POS is FULLY visible in WIN.

A GUI window whose body height is NOT an exact multiple of the line height
always shows one PARTIALLY visible row (Emacs fills the leftover pixels with
it).  Labelling that row puts a CLIPPED statuscolumn glyph on screen, which
reads as the gutter \"scrolling\".  Skip such rows: the gutter then only
shows complete glyphs.

`pos-visible-in-window-p' with PARTIALLY non-nil returns a 2-element list for
a fully visible position and a 6-element list when the character is only
partially on-screen.  (A TTY frame has no partial rows, so nothing is filtered
there.)"
  (let ((vis (pos-visible-in-window-p pos win t)))
    (and (listp vis) (= (length vis) 2))))

(defun sc--init ()
  "Delete all overlays and create fresh ones for the current window.
Called on EVERY post-command.  No flicker because redisplay runs
between commands, not within them — the delete+create is atomic."
  ;; Wipe all existing overlays before creating new ones
  (mapc #'delete-overlay sc--ovs)
  (setq sc--ovs nil)
  (setq-local line-prefix (sc--sep-str))
  (setq-local wrap-prefix (sc--sep-str))

  (let* ((win (get-buffer-window (current-buffer)))
         (cur (line-beginning-position)))
    (when win
      (let* ((we (window-end win t))
             (ws (window-start win))
             positions)
        (when (> we ws)
          ;; Collect visible line BOLs in order.
          ;;
          ;; `forward-line 0' SNAPS `window-start' TO A LINE BEGINNING: with
          ;; pixel/sub-line scrolling (GUI `window-vscroll'), `window-start'
          ;; can be MID-LINE.  Pushing that raw position made the first
          ;; overlay start mid-line, so its `line-prefix' never attached to the
          ;; line start and the top visible label was missing/misaligned —
          ;; which looked like the gutter was scrolling.  In a TTY vscroll is
          ;; always 0, so this never showed up there.
          (save-excursion
            (goto-char ws)
            (forward-line 0)
            (while (and (< (point) (point-max)) (< (point) we))
              (push (point) positions)
              (forward-line 1)
              (when (= (point) (car (last positions)))
                (setq we (point)))))
          ;; Drop rows that are only PARTIALLY visible: in a GUI frame whose
          ;; body height is not a multiple of the line height the last row (and
          ;; sometimes the first, after a sub-line scroll) is clipped, and a
          ;; `line-prefix' label on it shows up cut in half.
          ;;
          ;; Only for GRAPHICAL frames: a TTY has no partially visible rows,
          ;; and in batch `pos-visible-in-window-p' reports nothing as visible.
          (setq positions (nreverse positions))
          (when (display-graphic-p (window-frame win))
            (setq positions
                  (cl-remove-if-not (lambda (p) (sc--row-fully-visible-p p win))
                                    positions)))
          (setq sc--pairs (sc--make-pairs positions))

          ;; Create a fresh overlay for every visible line
          (dolist (pair sc--pairs)
            (let* ((lab (car pair)) (pos (cdr pair))
                   (bookmark (sc--bookmark-glyph pos))
                   (ov (sc--make-ov pos)))
              (overlay-put ov 'sc-label lab)
              (if (= pos cur)
                  (progn
                    (overlay-put ov 'line-prefix (sc--current-str bookmark))
                    (overlay-put ov 'wrap-prefix (sc--bump-str)))
                (overlay-put ov 'line-prefix (sc--lab-str lab bookmark)))
              (push ov sc--ovs)))

          (setq sc--last-bol cur
                sc--last-ws ws
                sc--last-tick (buffer-chars-modified-tick)))))))

;; ═════════════════════════════════════════════════════════════════════════════
;;  Window scroll — fires BEFORE redisplay with new window-start already set
;; ═════════════════════════════════════════════════════════════════════════════

(defun sc--on-window-scroll (window _new-start)
  "Rebuild overlays when WINDOW scrolls.
Fires before the scrolled redisplay — overlays are correct when the
user sees them, preventing label shift flicker."
  (with-current-buffer (window-buffer window)
    (when sc-mode
      (sc--init))))

;; ═════════════════════════════════════════════════════════════════════════════
;;  Post-command — full sc--init on every command
;; ═════════════════════════════════════════════════════════════════════════════

(defun sc--on-post-command ()
  "Post-command hook: full sc--init on EVERY command.
Simple, correct, no stale state.  Phase 1/2 double-buffer prevents flicker."
  (when (and sc-mode (not (minibufferp)))
    (sc--init)))

;; ═════════════════════════════════════════════════════════════════════════════
;;  Pre-redisplay — fires before every redisplay, catches scrolls from timers
;; ═════════════════════════════════════════════════════════════════════════════

(defun sc--on-pre-redisplay (window)
  "Check for changes before redisplay.
Replaces window-scroll-functions because that hook can miss scrolls
that were set explicitly outside a redisplay cycle (e.g. eat's timer
callback calling recenter).  Checks both window-start and buffer tick
so we catch both scroll events and non-scrolling output."
  (when (window-live-p window)
    (with-current-buffer (window-buffer window)
      (when sc-mode
        (let* ((ws (window-start window))
               (tick (buffer-chars-modified-tick))
               (ws-changed (or (null sc--last-ws) (/= ws sc--last-ws)))
               (tick-changed (or (null sc--last-tick) (/= tick sc--last-tick))))
          (when (or ws-changed tick-changed)
            (setq sc--last-ws ws
                  sc--last-tick tick)
            (sc--init)))))))

;; ═════════════════════════════════════════════════════════════════════════════
;;  Window resize
;; ═════════════════════════════════════════════════════════════════════════════

(defun sc--on-window-size-change (_frame)
  "Window-size-change-functions hook — full re-init on resize."
  (when sc-mode
    (sc--init)))

;; ═════════════════════════════════════════════════════════════════════════════
;;  After-change — no-op, tick comparison in post-command handles edits
;; ═════════════════════════════════════════════════════════════════════════════

(defun sc--on-after-change (&rest _) )

;; ═════════════════════════════════════════════════════════════════════════════
;;  Jump — type a gutter label to move point to that line
;; ═════════════════════════════════════════════════════════════════════════════
;; Restored from the pre-5.1 statuscolumn.  The bolt/jump indicator is gone
;; (the current line now shows a minor-mode glyph), so this only reads the
;; labels and moves point.  Bound to C-c j in keybinds.el.

(defun sc-avy-goto-line ()
  "Jump to a visible line by typing its label (a-z, punctuation).
Labels are the ones drawn in the statuscolumn gutter; they are read from
`sc--pairs', which `sc--init' refreshes on every command.  Typing narrows the
candidates by label prefix; point moves to the line of the unique match and the
previous position is pushed on the mark ring."
  (interactive)
  (sc--init)
  (let ((candidates (copy-sequence sc--pairs))
        (input ""))
    (when (null candidates)
      (user-error "No visible lines with labels"))
    (while (cdr candidates)
      (let ((char (read-key (concat "Jump to label (" input "): "))))
        (cond
         ((eq char ?\e) (user-error "Quit"))
         ((eq char ?\C-g) (keyboard-quit))
         ((not (or (characterp char) (integerp char)))
          (user-error "No match"))
         (t
          (setq input (concat input (string char)))
          (setq candidates
                (cl-remove-if-not
                 (lambda (c)
                   (string-prefix-p input (string-trim (car c)) t))
                 candidates))
          (when (null candidates) (user-error "No match"))))))
    (when candidates
      (push-mark)
      (goto-char (cdar candidates))
      (sc--init))))

;; ═════════════════════════════════════════════════════════════════════════════
;;  sc-mode
;; ═════════════════════════════════════════════════════════════════════════════

(define-minor-mode sc-mode
  "Statuscolumn with letter jump labels."
  :lighter "" :global nil
  (if sc-mode
      (progn
        (setq-local display-line-numbers nil)
        (setq-local left-margin-width 2)
        (when-let* ((win (get-buffer-window (current-buffer))))
          (set-window-margins win 2 (cdr (window-margins win)))
          (sc--init))
        (add-hook 'post-command-hook #'sc--on-post-command nil 'local)
        (add-hook 'after-change-functions #'sc--on-after-change nil 'local))
    (remove-hook 'post-command-hook #'sc--on-post-command 'local)
    (remove-hook 'after-change-functions #'sc--on-after-change 'local)
    (mapc #'delete-overlay sc--ovs)
    (setq sc--ovs nil sc--pairs nil
          sc--last-bol nil sc--last-ws nil sc--last-tick nil)
    (kill-local-variable 'line-prefix)
    (kill-local-variable 'wrap-prefix)
    (kill-local-variable 'display-line-numbers)
    (kill-local-variable 'left-margin-width)
    (when-let* ((win (get-buffer-window (current-buffer))))
      (set-window-margins win 0 (cdr (window-margins win))))))

;; ═════════════════════════════════════════════════════════════════════════════
;;  Global mode
;; ═════════════════════════════════════════════════════════════════════════════

(define-minor-mode global-sc-mode
  "Global statuscolumn with letter labels."
  :global t :lighter ""
  (if global-sc-mode
      (progn
        (setq-default left-margin-width 2)
        (global-sc-mode--enable-all)
        (add-hook 'after-change-major-mode-hook #'global-sc-mode--enable-buffer)
        (add-hook 'window-size-change-functions #'sc--on-window-size-change)
        (add-hook 'window-scroll-functions #'sc--on-window-scroll)
        (add-hook 'pre-redisplay-functions #'sc--on-pre-redisplay))
    (global-sc-mode--disable-all)
    (remove-hook 'after-change-major-mode-hook #'global-sc-mode--enable-buffer)
    (remove-hook 'window-size-change-functions #'sc--on-window-size-change)
    (remove-hook 'window-scroll-functions #'sc--on-window-scroll)
    (remove-hook 'pre-redisplay-functions #'sc--on-pre-redisplay)))

(defun global-sc-mode--enable-buffer ()
  (when (and global-sc-mode (not sc-mode)) (sc-mode 1)))

(defun global-sc-mode--enable-all ()
  (dolist (buf (buffer-list))
    (with-current-buffer buf (global-sc-mode--enable-buffer))))

(defun global-sc-mode--disable-all ()
  (dolist (buf (buffer-list))
    (with-current-buffer buf (when sc-mode (sc-mode -1)))))

(provide 'statuscolumn)
;; statuscolumn.el ends here
