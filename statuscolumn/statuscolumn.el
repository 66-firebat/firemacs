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
  "Face for  icon on wrapped CURRENT-line continuation lines.")
(defface sc-wrap-icon-dim '((t (:foreground "#ff4400" :background "#2b2b2b")))
  "Face for  icon on wrapped NON-CURRENT continuation lines.")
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

(defun sc--slice-icon ()
  "Return a Nerd Font scrollbar-thumb icon based on point's position."
  (let* ((total (max 1 (1- (point-max))))
         (pct (/ (float (1- (point))) total))
         (band (floor (* 8 pct))))
    (cond
     ((>= pct 1.0)  "󰪥")
     ((= band 0)    "󰄰")
     ((= band 1)    "󰪞")
     ((= band 2)    "󰪟")
     ((= band 3)    "󰪠")
     ((= band 4)    "󰪡")
     ((= band 5)    "󰪢")
     ((= band 6)    "󰪣")
     ((= band 7)    "󰪤")
     (t             "󰪤"))))

(defun sc--line-slice-icon ()
  "Return a Nerd Font scrollbar-thumb icon based on the cursor's
position within the current line (character offset from BOL).
Uses the same 8-band mapping as `sc--slice-icon'.

On empty lines (0 characters) returns 󰄰."
  (let* ((bol (line-beginning-position))
         (eol (line-end-position))
         (total (max 1 (- eol bol)))
         (pct (/ (float (- (point) bol)) total))
         (band (floor (* 8 pct))))
    (cond
     ((>= pct 1.0)  "󰪥")
     ((= band 0)    "󰄰")
     ((= band 1)    "󰪞")
     ((= band 2)    "󰪟")
     ((= band 3)    "󰪠")
     ((= band 4)    "󰪡")
     ((= band 5)    "󰪢")
     ((= band 6)    "󰪣")
     ((= band 7)    "󰪤")
     (t             "󰪤"))))

(defvar sc--mark-map nil
  "Hash table: buffer position → mark character string.
Built by `sc--build-mark-map' for the current buffer.")

(defvar sc--recent-marks nil
  "Alist of (BOL . CHAR) — most recently set mark for each line.")

(defun sc--track-recent-mark (char &optional pos &rest _)
  (let ((bol (save-excursion
               (goto-char (or pos (point)))
               (line-beginning-position))))
    (setq sc--recent-marks
          (cl-remove-if (lambda (p) (= (cdr p) char)) sc--recent-marks))
    (push (cons bol char) sc--recent-marks)
    (when (> (length sc--recent-marks) 50)
      (setq sc--recent-marks (cl-subseq sc--recent-marks 0 50)))))




;; ── Mark store accessor ─────────────────────────────────────────────
;; All mark reads go through `sc--mark-position'.  No mark store exists yet.
;; Until the replacement store (global, register-backed; see PLAN.md, Phase 1)
;; exists, every read returns nil and the statuscolumn shows `?' for marked
;; lines instead of a real glyph.
;; Replace the body of `sc--mark-position' to wire in the new store.

(defun sc--mark-position (_char)
  "Return the position of mark CHAR, or nil when no store is available."
  nil)

(defun sc--mark-store-missing-p ()
  "Non-nil when no mark store exists.  Currently always true."
  t)

(defun sc--line-mark-glyph (pos)
  "Return the mark glyph for the line at POS, or `?' when the store is missing.
With no store, every visible line shows `?' in the mark column, so the
broken state is visible rather than silently blank."
  (if (sc--mark-store-missing-p)
      "?"
    (gethash pos sc--mark-map)))

(defun sc--build-mark-map ()
  "Build map of line-beginning positions to mark glyphs.
With no mark store, `sc--mark-position' returns nil everywhere, so this map
is empty and the statuscolumn renders `?' only where a store reports a mark."
  (setq sc--mark-map (make-hash-table :test 'eql))
  (dolist (char (append (number-sequence ?a ?z) (number-sequence ?A ?Z)))
    (let ((pos (sc--mark-position char)))
      (when (and (numberp pos) (> pos 0) (<= pos (point-max)))
        (let ((bol (save-excursion
                     (goto-char pos) (line-beginning-position))))
          (puthash bol (string char) sc--mark-map))))))

(defun sc--current-str (&optional mark)
  "Prefix for the current line: sp + sp + (mark or sp) + sp + icon + sp + ┃ + sp."
  (let ((icon (if sc--jump-active "󰠠" (sc--slice-icon))))
    (concat (propertize "  " 'face 'sc-current-face)
            (if mark (propertize mark 'face 'sc-current-face)
              (propertize " " 'face 'sc-current-face))
            (propertize " " 'face 'sc-current-face)
            (propertize icon 'face 'sc-current-face)
            (propertize " " 'face 'sc-current-face)
            (propertize "┣ " 'face 'sc-bump))))

(defun sc--lab-str (label &optional mark)
  "Prefix: sp + (mark or sp) + sp + label + │ + sp.  8 cells.
The label is squared for display only (sc--encircle), so a glyph occupies
1 cell like the ASCII letter it replaces.  LABEL is already padded to
two cells by `sc--label-pad', so it is rendered exactly as given."
  (let ((glyph (sc--encircle label)))
    (concat (propertize "  " 'face 'sc-label-face)
            (if mark (propertize mark 'face 'sc-label-face)
              (propertize " " 'face 'sc-label-face))
            (propertize " " 'face 'sc-label-face)
            (propertize glyph 'face 'sc-label-face)
            (propertize "│ " 'face 'sc-sep))))

(defun sc--sep-str ()
  "Wrap prefix for non-current continuation lines —  ┃.  8 chars."
  (concat (propertize "    " 'face 'sc-sep)
          (propertize "" 'face 'sc-wrap-icon-dim)
          (propertize " " 'face 'sc-sep)
          (propertize "│ " 'face 'sc-sep)))

(defun sc--bump-str ()
  "Wrap prefix for current continuation lines —  ┣.  8 chars."
  (concat (propertize "    " 'face 'sc-bump)
          (propertize "" 'face 'sc-wrap-icon)
          (propertize " " 'face 'sc-bump)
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
(defvar-local sc--jump-active nil
  "Non-nil while ; jump is active — replaces slice icon with 󰠠.")

;; ═════════════════════════════════════════════════════════════════════════════
;;  Init — delete all overlays, create fresh for every visible line
;; ═════════════════════════════════════════════════════════════════════════════

(defun sc--init ()
  "Delete all overlays and create fresh ones for the current window.
Called on EVERY post-command.  No flicker because redisplay runs
between commands, not within them — the delete+create is atomic."
  ;; Wipe all existing overlays before creating new ones
  (mapc #'delete-overlay sc--ovs)
  (setq sc--ovs nil)
  (setq-local line-prefix (sc--sep-str))
  (setq-local wrap-prefix (sc--sep-str))
  (sc--build-mark-map)

  (let* ((win (get-buffer-window (current-buffer)))
         (cur (line-beginning-position)))
    (when win
      (let* ((we (window-end win t))
             (ws (window-start win))
             positions)
        (when (> we ws)
          ;; Collect visible line BOLs in order
          (save-excursion
            (goto-char ws)
            (while (and (< (point) (point-max)) (< (point) we))
              (push (point) positions)
              (forward-line 1)
              (when (= (point) (car (last positions)))
                (setq we (point)))))
          (setq positions (nreverse positions))
          (setq sc--pairs (sc--make-pairs positions))

          ;; Create a fresh overlay for every visible line
          (dolist (pair sc--pairs)
            (let* ((lab (car pair)) (pos (cdr pair))
                   (mark (sc--line-mark-glyph pos))
                   (ov (sc--make-ov pos)))
              (overlay-put ov 'sc-label lab)
              (if (= pos cur)
                  (progn
                    (overlay-put ov 'line-prefix (sc--current-str mark))
                    (overlay-put ov 'wrap-prefix (sc--bump-str)))
                (overlay-put ov 'line-prefix (sc--lab-str lab mark)))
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
;;  Jump commands
;; ═════════════════════════════════════════════════════════════════════════════

(defun sc-avy-goto-line ()
  "Jump to a visible line by typing its label (a-z, punctuation)."
  (interactive)
  (let ((sc--jump-active t))
    (unwind-protect
        (progn
          (sc--init)
          (let* ((candidates (copy-sequence sc--pairs)) (input ""))
            (when (null candidates) (user-error "No visible lines"))
            (while (cdr candidates)
              (condition-case nil
                  (let ((char (read-key input)))
                    (cond ((= char ?\e) (user-error "Quit"))
                          ((= char ?\C-g) (keyboard-quit))
                          (t (setq input (concat input (string char)))
                             (setq candidates
                                   (cl-remove-if-not
                                    (lambda (c)
                                      (string-prefix-p input (string-trim (car c)) t))
                                    candidates))
                             (when (null candidates) (user-error "No match")))))
                (quit () (user-error "Quit"))))
            (when candidates
              (let ((target (cdar candidates)))
                (push-mark)
                (goto-char target)))))
      (setq sc--jump-active nil)
      (sc--init))))

;;;###autoload
(defun sc-avy-goto-char-2 ()
  "Like `avy-goto-char-2' but shows bolt icon (󰠠) in statuscolumn.
Saves the current position on the mark ring before jumping."
  (interactive)
  (push-mark)
  (setq sc--jump-active t)
  (sc--init)
  (unwind-protect
      (call-interactively 'avy-goto-char-2)
    (setq sc--jump-active nil)
    (sc--init)))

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
        (when-let ((win (get-buffer-window (current-buffer))))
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
    (when-let ((win (get-buffer-window (current-buffer))))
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
