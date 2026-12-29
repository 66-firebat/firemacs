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

(defcustom buffer-jumper-picker-label-width 3
  "Cell width the vai jump label is padded to in the picker.
Labels are rendered as an affixation prefix; the completion candidate itself
stays the plain buffer name."
  :type 'integer)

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
  "Return the completion string for ITEM: the buffer name.
The string IS the buffer name so every consumer resolves it directly:
`switch-to-buffer', `kill-buffer', and Embark's buffer actions all work on a
candidate without a lookup table.  The vai jump label is drawn separately by
`buffer-jumper--picker-affixation', so the row still reads \"label  name\"."
  (buffer-name (plist-get item :buffer)))

(defun buffer-jumper--picker-affixation (cands items)
  "Return affixation rows for CANDS taken from ITEMS.
Each row is (CANDIDATE PREFIX SUFFIX), the form an `affixation-function'
returns.  PREFIX is the item's vai jump label padded to
`buffer-jumper-picker-label-width' cells plus one space, so buffer names stay
aligned while the completion string itself remains the bare buffer name."
  (let ((by-string (mapcar (lambda (item)
                             (cons (buffer-jumper--picker-candidate-string item) item))
                           items)))
    (mapcar (lambda (cand)
              (list cand (buffer-jumper--picker-label-prefix cand by-string) ""))
            cands)))

(defun buffer-jumper--picker-label-prefix (cand by-string)
  "Return the padded jump-label prefix for CAND from BY-STRING.
BY-STRING maps candidate strings to picker items.  Empty when the item has no
label, so an unlabeled row simply aligns on the buffer name."
  (let* ((item (cdr (assoc cand by-string)))
         (label (and item (plist-get item :label))))
    (if (and label (not (string-empty-p label)))
        (format (format "%%-%ds " buffer-jumper-picker-label-width) label)
      "")))

(defun buffer-jumper--picker-annotation (cand items)
  "Return an affixation row putting the jump label LEFT of CAND.
ITEMS is the picker's item list.  The row is (CAND PREFIX SUFFIX): consult's
`consult--read-affixate' passes a cons through unchanged, whereas a plain string
would become a RIGHT-aligned suffix.  Returning the row keeps the label on the
left, so the picker still reads \"label  name\"."
  (list cand
        (buffer-jumper--picker-label-prefix
         cand
         (mapcar (lambda (item)
                   (cons (buffer-jumper--picker-candidate-string item) item))
                 items))
        ""))

;; ── Buffer picker: consult front end ───────────────────────────────────
;; One flat list in global MRU order, every buffer, no groups.  The selection
;; opens on the previous buffer (rank 2).  Choosing a row switches to it.
;; Like the nvim picker (`pick_buffers' in mru.lua), the list is not re-sorted,
;; and the chosen buffer replaces the current one in the window.

(defun buffer-jumper--picker-delete (item)
  "Kill the buffer of picker ITEM without asking.
Acts on the highlighted candidate, not on `current-buffer', and does not switch
windows.  Forced: a modified buffer is discarded and a terminal's process ends
with it.  Deliberately no confirmation -- the picker is a repeated, deliberate
action and a prompt per row is noise (and would leave text in the echo area)."
  (let ((buf (plist-get item :buffer)))
    (when (buffer-live-p buf)
      ;; `kill-buffer' only prompts for modified buffers on its INTERACTIVE
      ;; path, so calling it directly is already a force kill.  The modified
      ;; flag is deliberately left alone: clearing it would suppress the
      ;; auto-save on kill and lose the user's chance to recover the text.
      ;; Only the process query function is disabled, so a terminal dies with
      ;; its buffer instead of asking.
      (let ((kill-buffer-query-functions nil))
        (kill-buffer buf)))))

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
  "Kill the highlighted picker row's buffer, then reopen at the same row.
Uses the row vertico has highlighted.  Reopening refreshes the list, like
nvim's `dd' in the Snacks picker, and restores the cursor to the position the
deleted row occupied so repeated deletes do not jump back to the top."
  (interactive)
  (let* ((cand (and (fboundp 'vertico--candidate) (vertico--candidate)))
         (cache buffer-jumper--picker-items-cache)
         (item (and cand cache
                    (buffer-jumper--picker-item-for-string cache cand)))
         ;; Remember the row's 0-based index so reopening keeps the cursor in
         ;; place instead of snapping back to the default row.
         (index (and item cache (cl-position item cache :test #'equal))))
    (when item
      (buffer-jumper--picker-delete item)
      (run-at-time 0 nil (lambda () (buffer-jumper-pick index))))
    ;; Close the current picker read so the timer above can reopen it cleaned at
    ;; the deleted row.  Guarded: `abort-recursive-edit' signals "No recursive
    ;; edit is in progress" if the read already ended (e.g. C-g arrived first or
    ;; a timer raced the exit), which surfaced as a spurious error in *Messages*.
    (when (minibufferp)
      (condition-case nil
          (abort-recursive-edit)
        (error nil)))))

(defun buffer-jumper--picker-category ()
  "Return the picker's completion category symbol.
Deliberately NOT `buffer'.  Marginalia advises `completion-metadata-get' and,
when asked for `affixation-function', looks up its own annotator for the
CATEGORY and returns that instead of the caller's:
  (when-let* ((cat ...) (annotator (marginalia--annotator cat)))
    (apply-partially #\='marginalia--affixate metadata annotator))
For the `buffer' category that replaced the jump labels with
size/mode/file-path.  A category Marginalia has no annotator for leaves our
`:annotate' affixation in place, so the labels show."
  'buffer-jumper-picker)

(defun buffer-jumper--picker-state ()
  "Return the state function that previews the highlighted buffer.
Preview uses consult's own buffer preview, so the highlight is shown in the
original window and the original buffer is restored on exit.  The final switch
is deliberately NOT part of the state: `buffer-jumper-pick' performs it itself,
so wiring consult's action in would switch twice and skip our bookkeeping."
  (consult--buffer-preview))

(defun buffer-jumper-pick (&optional index)
  "Pick a buffer from the global MRU list (consult), labels shown as prefixes.
The highlighted buffer is previewed in the original window as you move.
INDEX, when given, is the 0-based row to start on instead of the default --
used after a delete so the cursor stays where the deleted row was.  It is
clamped to the list, so deleting the last row lands on the new last row."
  (interactive)
  (let* ((items (buffer-jumper--picker-items))
         (default (buffer-jumper--picker-default items))
         (start (if index (nth (max 0 (min index (1- (length items)))) items) default))
         (cands (mapcar #'buffer-jumper--picker-candidate-string items))
         (_ (setq buffer-jumper--picker-items-cache items))
         (chosen (unwind-protect
                     (consult--read
                      cands
                      :prompt "Buffer: "
                      :sort nil
                      :require-match t
                      :keymap buffer-jumper-picker-map
                      :default (and start
                                    (buffer-jumper--picker-candidate-string start))
                      ;; The label is an annotation, so the candidate string
                      ;; stays the bare buffer name (see
                      ;; `buffer-jumper--picker-candidate-string').
                      :annotate (lambda (cand)
                                  (buffer-jumper--picker-annotation cand items))
                      ;; Preview the highlighted buffer. Candidates ARE buffer
                      ;; names, so consult's preview resolves them directly.
                      :state (buffer-jumper--picker-state)
                      :category (buffer-jumper--picker-category))
                   (setq buffer-jumper--picker-items-cache nil)))
         (item (and chosen
                    (seq-find (lambda (it)
                                (equal (buffer-jumper--picker-candidate-string it)
                                       chosen))
                              items))))
    (when item
      (switch-to-buffer (plist-get item :buffer)))))

;; ── Faces ───────────────────────────────────────────────────────────────
;; Killing a buffer is C-c C-k -> the stock `kill-buffer' (bound in
;; keybinds.el).  No kill command lives here: stock kill-buffer already
;; prompts, protects unsaved changes and live processes, and repopulates
;; the window itself.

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
