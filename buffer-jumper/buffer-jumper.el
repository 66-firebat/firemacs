;; -*- lexical-binding: t; -*-
;; =============================================================================
;;  buffer-jumper.el — buffer picker, jump labels, and kill.
;;
;;  The tab bar was removed: the buffer picker (C-c C-l) and vai jump labels are
;;  what remain.  Bindings live in keybinds.el (not in this file).
;; =============================================================================

;; ── Our own minor mode (no external package needed) ──────
(require 'cl-lib)
(require 'subr-x)
(require 'seq)
(defgroup buffer-jumper nil
  "Buffer picker and per-window tab bar."
  :group 'convenience
  :prefix "buffer-jumper-")

(defcustom buffer-jumper-picker-initial-rank 2
  "Rank the buffer picker starts on.  Rank 1 is the current buffer,
so 2 (the default) selects the previous buffer."
  :type 'integer
  :group 'buffer-jumper)

(defcustom buffer-jumper-exclude-buffers '("*scratch*" "*Messages*")
  "Buffer names never shown in the tab bar or the picker.
Buffers whose names start with a space are always excluded."
  :type '(repeat string)
  :group 'buffer-jumper)

(defvar buffer-jumper--labels-enabled nil
  "Non-nil when vai is loaded and labels are shown.")

(defun buffer-jumper-check-vai ()
  "Load vai.el and enable labels, or warn and disable them.
Returns non-nil when labels are enabled."
  (if (require 'vai nil t)
      (setq buffer-jumper--labels-enabled t)
    (setq buffer-jumper--labels-enabled nil)
    (display-warning 'buffer-jumper
                     "vai.el is not installed; jump labels are disabled.
Install it (vai/vai.el) and reload buffer-jumper."
                     :warning))
  buffer-jumper--labels-enabled)

(defun buffer-jumper-labels-enabled-p ()
  "Return non-nil when jump labels are on."
  buffer-jumper--labels-enabled)

(defun buffer-jumper-label (rank)
  "Return the jump label for 1-based RANK, or the empty string when labels are off."
  (if buffer-jumper--labels-enabled
      (vai-label-for-rank rank)
    ""))

;; ── Buffer picker: pure candidate list (no UI) ─────────────────────────
;; Global MRU order, the same model as the nvim Snacks picker: every buffer
;; in Emacs' own `buffer-list' order (most recent first), with no grouping.
;; Rank 1 is the current buffer.  Labels come from `buffer-jumper-label'.

(defun buffer-jumper--picker-excluded-p (buffer)
  "Return non-nil when BUFFER must not appear in the picker."
  (let ((name (buffer-name buffer)))
    (or (not (buffer-live-p buffer))
        (string-prefix-p " " name)
        (member name buffer-jumper-exclude-buffers))))

(defun buffer-jumper--picker-items ()
  "Return the picker candidates, most recent first.
Each item is a plist: (:buffer BUF :rank N :label STR).
Rank is 1-based and sequential; rank 1 is the current buffer."
  (let ((rank 0))
    (mapcar (lambda (buf)
              (setq rank (1+ rank))
              (list :buffer buf
                    :rank rank
                    :label (buffer-jumper-label rank)))
            (cl-remove-if #'buffer-jumper--picker-excluded-p (buffer-list)))))

(defun buffer-jumper--picker-default (items)
  "Return the item selected when the picker opens.
That is the rank `buffer-jumper-picker-initial-rank' (the previous buffer by
default).  Falls back to the first item when there is no such rank."
  (or (seq-find (lambda (it)
                  (= (plist-get it :rank) buffer-jumper-picker-initial-rank))
                items)
      (car items)))

(defun buffer-jumper--picker-candidate-string (item)
  "Return the completion string for ITEM: label, then buffer name.
Unique per buffer, so consult can select by it."
  (let ((label (plist-get item :label))
        (name (buffer-name (plist-get item :buffer))))
    (if (and label (not (string-empty-p label)))
        (format "%-3s %s" label name)
      name)))

;; ── Buffer picker: consult front end ───────────────────────────────────
;; One flat list in global MRU order, every buffer, no groups.  The selection
;; opens on the previous buffer (rank 2).  Choosing a row switches to it.
;; Like the nvim picker (`pick_buffers' in mru.lua), the list is not re-sorted,
;; and the chosen buffer replaces the current one in the window.

(defun buffer-jumper--picker-delete (item)
  "Kill the buffer of picker ITEM after confirmation.
Acts on the highlighted candidate, not on `current-buffer', and does not
switch windows.  Always asks first.  Killing a terminal also ends its process."
  (let ((buf (plist-get item :buffer)))
    (when (and (buffer-live-p buf)
               (y-or-n-p (format "Kill buffer %s? " (buffer-name buf))))
      (kill-buffer buf))))

(defun buffer-jumper--picker-item-for-string (items string)
  "Return the item in ITEMS whose candidate string is STRING, or nil."
  (seq-find (lambda (it)
              (equal (buffer-jumper--picker-candidate-string it) string))
            items))

;; The picker's input line ("1/4    Buffer:") is the minibuffer prompt, drawn with
;; `minibuffer-prompt'.  Dark #2b2b2b background with the #ff4400 orange text.
(set-face-attribute 'minibuffer-prompt nil
                    :background "#2b2b2b" :foreground "#ff4400")

;; The highlighted (selected) candidate in the picker is drawn with `vertico-current'.
;; Dark #2b2b2b background, #1bfd9c accent text.
;; `vertico-current' only exists once vertico has loaded, which can be after this file.
;; Set it then, so loading buffer-jumper never fails on a missing face.
(with-eval-after-load 'vertico
  (set-face-attribute 'vertico-current nil
                      :background "#2b2b2b" :foreground "#1bfd9c"))

(defvar buffer-jumper-picker-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map minibuffer-local-map)
    map)
  "Keymap active only inside the buffer picker's minibuffer.
Its keys are bound in keybinds.el, not here.")

(defvar buffer-jumper--picker-items-cache nil
  "The item list shown by the open picker, so delete can find the highlight.")

(defun buffer-jumper-picker-delete-highlighted ()
  "Kill the highlighted picker row's buffer (after confirmation), then reopen.
Uses the row vertico has highlighted.  Reopening refreshes the list, like
nvim's `dd' in the Snacks picker."
  (interactive)
  (let* ((cand (and (fboundp 'vertico--candidate) (vertico--candidate)))
         (item (and cand buffer-jumper--picker-items-cache
                    (buffer-jumper--picker-item-for-string
                     buffer-jumper--picker-items-cache cand))))
    (when item
      (buffer-jumper--picker-delete item)
      (run-at-time 0 nil #'buffer-jumper-pick))
    (when (minibufferp)
      (abort-recursive-edit))))

(defun buffer-jumper-pick ()
  "Pick a buffer from the global MRU list (consult), labels shown as prefixes."
  (interactive)
  (let* ((items (buffer-jumper--picker-items))
         (default (buffer-jumper--picker-default items))
         (cands (mapcar #'buffer-jumper--picker-candidate-string items))
         (_ (setq buffer-jumper--picker-items-cache items))
         (chosen (unwind-protect
                     (consult--read
                      cands
                      :prompt "Buffer: "
                      :sort nil
                      :require-match t
                      :keymap buffer-jumper-picker-map
                      :default (and default
                                    (buffer-jumper--picker-candidate-string default))
                      :category 'buffer)
                   (setq buffer-jumper--picker-items-cache nil)))
         (item (and chosen
                    (seq-find (lambda (it)
                                (equal (buffer-jumper--picker-candidate-string it)
                                       chosen))
                              items))))
    (when item
      (switch-to-buffer (plist-get item :buffer)))))

;; ── Kill ────────────────────────────────────────────────────────────────

(defun buffer-jumper-kill ()
  "Kill the current buffer after confirmation, then show the previous buffer.
Always asks first.  For a terminal buffer, killing it also ends its process.
The previous buffer is the native most-recently-used choice, `other-buffer'.

The echo area is cleared explicitly afterwards.  `y-or-n-p' leaves its prompt
(\"Kill buffer X? (y or n) y\") in the echo area, and Emacs only clears that on
the next command's redisplay -- so the stale prompt would be drawn over the
buffer we just switched to.  `message nil' clears it now."
  (interactive)
  (let ((buf (current-buffer)))
    (when (y-or-n-p (format "Kill buffer %s? " (buffer-name buf)))
      (switch-to-buffer (other-buffer buf))
      (kill-buffer buf)
      ;; Clear the stale y-or-n-p prompt so it does not linger over the newly
      ;; shown buffer while redisplay catches up.
      (message nil))))

(set-face-attribute 'minibuffer-prompt nil
                    :background "#2b2b2b" :foreground "#ff4400")

;; The highlighted (selected) candidate in the picker is drawn with `vertico-current'.
;; Dark #2b2b2b background, #1bfd9c accent text.
;; `vertico-current' only exists once vertico has loaded, which can be after this file.
;; Set it then, so loading buffer-jumper never fails on a missing face.
(with-eval-after-load 'vertico
  (set-face-attribute 'vertico-current nil
                      :background "#2b2b2b" :foreground "#1bfd9c"))

(provide 'buffer-jumper)
;; buffer-jumper.el ends here
