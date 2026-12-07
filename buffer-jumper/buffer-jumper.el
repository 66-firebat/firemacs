;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  tabline.el — Scratch-built per-window tab line (v4)
;;
;;  NO tabline package internals.  Everything built from raw Emacs Lisp.
;;
;;  Architecture:
;;    Each window has a `my/tabline-data' parameter containing all tab
;;    state.  The header-line-format has two :eval elements:
;;      [0] group-icon + line number
;;      [1] tab bar (fully self-rendered)
;;
;;  Bindings live in keybinds.el (not in this file).
;;  FILES: LOGIC.md, PLAN.md, ISSUES.md
;; =============================================================================

;; ── Our own minor mode (no external package needed) ──────
(require 'cl-lib)

(defgroup buffer-jumper nil
  "Buffer picker and per-window tab bar."
  :group 'convenience
  :prefix "buffer-jumper-")

(defcustom buffer-jumper-tabline-enable t
  "When non-nil, show the per-window tab bar in the header line.
Set this to nil in init.el to turn the tab bar off."
  :type 'boolean
  :group 'buffer-jumper)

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

;; ── Jump labels (vai) ───────────────────────────────────────────────────
;; The two-letter labels come from vai.el.  If vai is missing, we warn once
;; and turn the labels off, so the tab bar still works.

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

(defvar tabline-mode-map (make-sparse-keymap)
  "Keymap for tabline-mode.")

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
The previous buffer is the native most-recently-used choice, `other-buffer'."
  (interactive)
  (let ((buf (current-buffer)))
    (when (y-or-n-p (format "Kill buffer %s? " (buffer-name buf)))
      (switch-to-buffer (other-buffer buf))
      (kill-buffer buf))))

(defun my/ct--remove-window-headers ()
  "Clear every window's tabline header: the window parameter and its local header."
  (dolist (w (window-list))
    (when (window-live-p w)
      (set-window-parameter w 'my/tabline-header nil)
      (with-selected-window w
        (kill-local-variable 'header-line-format)))))

(defun buffer-jumper-apply-tabline-setting ()
  "Turn the tab bar on or off to match `buffer-jumper-tabline-enable'.
Turning it off also removes every window's header, so nothing is left behind."
  (if buffer-jumper-tabline-enable
      (tabline-mode 1)
    (tabline-mode -1)
    (my/ct--remove-window-headers)))

(defcustom tabline-display-line-format 'header-line-format
  "Variable used to display the tabline."
  :type 'symbol
  :group 'tabline)

(define-minor-mode tabline-mode
  "Minor mode for tabline display.

When enabled, the header line shows a group-organized, MRU-ordered
tab bar with icons.  All rendering is self-built in raw Emacs Lisp."
  :global t
  :keymap tabline-mode-map)

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 1 — Custom faces                                  ║
;; ╚══════════════════════════════════════════════════════════════╝

;; The tabline's gaps and bare text use the stock `header-line' face.  Its default
;; background is the grey #BFBFBF, which showed around the tabs.  Set it to the
;; dark palette colour so the whole bar sits on #2b2b2b.
(set-face-attribute 'header-line nil :background "#2b2b2b" :foreground "#ff4400")

(defface my/ct-tab-selected
  '((t (:background "#8C8C8C" :foreground "#2b2b2b")))
  "Face for the selected tab."
  :group 'tabline)

(defface my/ct-tab-unselected
  '((t (:background "#5C5C5C" :foreground "#2b2b2b")))
  "Face for unselected tabs."
  :group 'tabline)

(defface my/ct-group-icon
  '((t (:background "#2b2b2b" :foreground "#ff4400" :weight bold)))
  "Face for the group icon segment."
  :group 'tabline)

(defface my/ct-overflow
  '((t (:foreground "#ff4400" :background "#2b2b2b" :weight bold)))
  "Face for the overflow indicator."
  :group 'tabline)

(defface my/ct-group-separator
  '((t (:background "#ff4400" :foreground "#2b2b2b")))
  "Face for the group separator icon."
  :group 'tabline)

(defface my/ct-group-linenumber
  '((t (:background "#ff4400" :foreground "#2b2b2b" :weight bold)))
  "Face for the group line number segment."
  :group 'tabline)

(defvar my/ct--overflow-icons
  [" "       ;; 0 — unused (no overflow)
   "󰲠"      ;; 1
   "󰲢"      ;; 2
   "󰲤"      ;; 3
   "󰲦"      ;; 4
   "󰲨"      ;; 5
   "󰲪"      ;; 6
   "󰲬"      ;; 7
   "󰲮"      ;; 8
   "󰲰"      ;; 9
   "󰲲"]     ;; 10+ — overflow count > 9
  "Nerd Font icons for the overflow tab indicator.")

(defun my/ct--overflow-str (count)
  "Return \" ICON\" for COUNT hidden tabs."
  (format " %s" (aref my/ct--overflow-icons (min count 10))))

(defun my/ct--count-str (count)
  "Return \" ICON\" for COUNT buffers in the group (the group count glyph).
Uses the same digit icons as the overflow table; 10+ shows the last icon."
  (format " %s" (aref my/ct--overflow-icons (min (max count 0) 10))))

(defun my/ct--process-name (buffer)
  "Return the process name for BUFFER: the live process, else the buffer name."
  (let ((proc (get-buffer-process buffer)))
    (if proc (process-name proc) (buffer-name buffer))))

(defun my/ct--user ()
  "Return the OS user name shown after the colon in a tab."
  (user-login-name))

(defun my/ct--filetype-icon (buffer)
  "Return the filetype icon for BUFFER as a plain one-cell string (nerd-icons).
Falls back to a generic file icon when nerd-icons has none for the mode."
  (let* ((icon (with-current-buffer buffer
                 (and (fboundp 'nerd-icons-icon-for-buffer)
                      (nerd-icons-icon-for-buffer))))
         (plain (and (stringp icon) (substring-no-properties icon))))
    (if (and plain (not (string-empty-p plain)))
        plain
      "")))

(defun my/ct--tab-text (buffer rank)
  "Return the tab text for BUFFER: `LABEL  PROCESS:USER  ICON'.
Example: `aa  bash:firebat  '.  RANK is the 1-based MRU position for the vai
label.  Without labels the leading gap is dropped; without an icon the trailing
gap is dropped."
  (let* ((label (buffer-jumper-label (or rank 1)))
         (head  (if (string-empty-p label) "" (concat label "  ")))
         (who   (format "%s:%s" (my/ct--process-name buffer) (my/ct--user)))
         (icon  (my/ct--filetype-icon buffer))
         (tail  (if (string-empty-p icon) "" (concat "  " icon))))
    (concat head who tail)))

(defun my/ct--join-bar (head tabs)
  "Join HEAD (the block + count glyph) and TABS with 5 spaces between tabs."
  (concat head (mapconcat #'identity tabs "     ")))

(defun my/ct--fit-tabs (head tabs width)
  "Return TABS trimmed from the RIGHT until HEAD + TABS fits WIDTH cells.
Whole tabs are dropped; a tab is never cut mid-label.  The leftmost (current)
tab is always kept, as in nvim tabs.lua."
  (let ((kept (copy-sequence tabs)))
    (while (and (> (length kept) 1)
                (> (string-width (my/ct--join-bar head kept)) width))
      (setq kept (butlast kept)))
    kept))

(defun my/ct--compose-bar (count-glyph labels tabs)
  "Assemble the bar: block marker, COUNT-GLYPH, then TABS joined by 5 spaces.
LABELS is accepted for the spec's shape; the tab strings already carry them."
  (ignore labels)
  (concat "█" count-glyph "  "
          (mapconcat #'identity tabs "     ")))

(defface my/ct-modified
  '((t (:foreground "#ff4400")))
  "Face for the modified marker."
  :group 'tabline)

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 2 — Buffer grouping & categories                  ║
;; ╚══════════════════════════════════════════════════════════════╝

(defvar my/tab-group-categories
  '(("Code"    "󰣕"   emacs-lisp-mode lisp-mode python-mode go-mode
               rust-mode java-mode c-mode c++-mode c-ts-mode
               c++-ts-mode javascript-mode js-mode js2-mode
               typescript-mode tsx-mode css-mode web-mode
               nix-mode sh-mode bash-mode yaml-mode json-mode sql-mode)
    ("Docs"    ""   org-mode markdown-mode text-mode)
    ("Config"  ""   conf-mode)
    ("Dired"   "󰙅"   dired-mode)
    ("Ghostel" ""   ghostel-mode)
    ("Broot"   "󰙅"   broot-mode)
    ("Tools"   ""   magit-mode vterm-mode
               help-mode apropos-mode Info-mode)
    ("Buffers" ""))
  "Tab group categories.  Each entry: (NAME ICON MODE...).")

(defun my/tab-group-for-buffer (&optional buffer)
  "Return list containing group name for BUFFER, or nil if excluded."
  (with-current-buffer (or buffer (current-buffer))
    (let ((mode major-mode)
          (bname (buffer-name)))
      (when (and (not (string-prefix-p " " bname))        ; OPEN 1 (when)
                 (not (member bname buffer-jumper-exclude-buffers)))
        (catch 'found                                      ; OPEN 1 (catch)
          (dolist (cat my/tab-group-categories)            ; OPEN 1 (dolist)
            (when (and (cddr cat)                          ; OPEN 1 (when)
                       (memq mode (cddr cat)))
              (throw 'found (list (car cat)))))            ; OPEN 1 (throw) CLOSE 1
          (when-let ((catch-all                             ; OPEN 1 (when-let)
                     (assoc "Buffers" my/tab-group-categories)))
            (list (car catch-all))))))))                   ; OPEN 1 (list) CLOSE 3

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 3 — Per-window data (window parameter, copy-once) ║
;; ╚══════════════════════════════════════════════════════════════╝

;; Each window gets its own data via window-parameter.
;; All reads are immediately copy-tree'd to eliminate any chance
;; of cons-cell sharing between windows.

(defvar my/ct--mru-store nil
  "The single shared tab data plist (MRU, groups, selection).
One list for the whole session, as in nvim: every window reads and writes it.
Only the tabline DISPLAY is per window (see `my/ct--install-window-header').")

(defun my/ct--mru-store-get ()
  "Return a copy of the shared tab data plist, or an empty one."
  (or (copy-tree my/ct--mru-store)
      (list :groups nil :selected nil :mru nil :scroll nil)))

;; ── Shared MRU helpers (one list for the whole session) ─────────────────────
(defun my/ct--mru-list ()
  "Return the one shared MRU as a flat list of live buffers, most recent first.
Built from the shared `:mru' groups, so it is the same for every window."
  (let ((out '()))
    (dolist (cell (plist-get my/ct--mru-store :mru))
      (dolist (b (cdr cell))
        (when (and (buffer-live-p b) (not (memq b out)))
          (push b out))))
    (nreverse out)))

(defun my/ct--rank-of-buffer (buffer)
  "Return BUFFER's 1-based global MRU rank, or nil if it is not in the shared MRU."
  (let ((i 0) (rank nil))
    (dolist (b (my/ct--mru-list))
      (setq i (1+ i))
      (when (and (null rank) (eq b buffer)) (setq rank i)))
    rank))

(defun my/ct--rank-of-name (name)
  "Return the global MRU rank of the buffer named NAME, or nil."
  (let ((b (get-buffer name)))
    (and b (my/ct--rank-of-buffer b))))

(defun my/ct--run-mru-hook ()
  "Cross-window refresh: the shared MRU changed, so every window re-renders.
Only the SELECTED window's buffer promotes in the shared MRU (as nvim's BufEnter
does).  Other windows must not re-promote their own buffers, or they undo the
switch.  Then every live window is redrawn, so the other windows' labels shift
(the aa->ss change)."
  (let ((sel (selected-window)))
    (when (window-live-p sel)
      (my/ct--update-window sel)))
  (dolist (win (window-list))
    (when (window-live-p win)
      (unless (window-parameter win 'my/tabline-header)
        (my/ct--install-window-header win))
      (force-window-update win))))

(defun my/ct--get-data (&optional _window)
  "Return the shared tab-data plist.  WINDOW is accepted for callers but ignored."
  (my/ct--mru-store-get))

(defun my/ct--put-data (plist &optional _window)
  "Store PLIST as the shared tab data.  WINDOW is accepted but ignored."
  (setq my/ct--mru-store (copy-tree plist)))

(defun my/ct--groups (&optional window)
  (plist-get (my/ct--get-data window) :groups))

(defun my/ct--selected (&optional window)
  (plist-get (my/ct--get-data window) :selected))

(defun my/ct--mru (&optional window)
  (plist-get (my/ct--get-data window) :mru))

(defun my/ct--update-window (window)
  "Refresh tab data for WINDOW: add new buffers, promote current, save."
  (let* ((data     (my/ct--get-data window))
         (groups   (or (plist-get data :groups) '()))
         (mru      (or (plist-get data :mru) '()))
         (selected (or (plist-get data :selected) '()))
         (all-bufs (my/ct--visible-buffers))
         (win-buf  (window-buffer window)))
    ;; Groups: rebuild from all-bufs (fresh list each time)
    (let ((ng '()))
      (dolist (buf all-bufs)
        (when-let* ((grp (car (my/tab-group-for-buffer buf))))
          (let ((cell (assoc grp ng)))
            (if cell
                (setcdr cell (append (cdr cell) (list buf)))
              (push (cons grp (list buf)) ng)))))
      (setq groups ng))
    ;; MRU: keep stored order, filter killed, append new, promote current
    (setq mru (cl-remove-if (lambda (c) (null (cdr c)))
              (mapcar (lambda (c)
                        (cons (car c)
                              (cl-remove-if-not #'buffer-live-p (cdr c))))
                      mru)))
    (dolist (buf all-bufs)
      (when-let* ((grp (car (my/tab-group-for-buffer buf))))
        (let ((mcell (assoc grp mru)))
          (if mcell
              (unless (memq buf (cdr mcell))
                (setcdr mcell (append (cdr mcell) (list buf))))
            (push (cons grp (list buf)) mru)))))
    (setq mru (cl-remove-if (lambda (c) (null (cdr c))) mru))
    (let* ((win-group (car (my/tab-group-for-buffer win-buf)))
           (mcell (and win-group (assoc win-group mru))))
      (when (and mcell (memq win-buf (cdr mcell)))
        (let ((rest (delq win-buf (cdr mcell))))
          (setcdr mcell (cons win-buf rest)))))
    ;; Selection
    (let ((win-group (car (my/tab-group-for-buffer win-buf))))
      (setq selected (mapcar
                      (lambda (gcell)
                        (let* ((g (car gcell))
                               (pref (if (and win-group (equal g win-group)
                                              (memq win-buf (cdr gcell)))
                                         win-buf (car (cdr gcell)))))
                          (cons g pref)))
                      groups)))
    ;; Save with copy-tree for complete isolation
    (my/ct--put-data (list :groups groups :selected selected :mru mru :scroll nil) window)));; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 4 — Buffer list + group maintenance               ║
;; ╚══════════════════════════════════════════════════════════════╝

(defun my/ct--visible-buffers ()
  "Return all visible (non-excluded, live) buffers in buffer-list order."
  (delq nil                                                              ; OPEN 1 (delq)
        (mapcar (lambda (b)                                              ; OPEN 1 (mapcar)
                  (when (and (buffer-live-p b)                           ; OPEN 1 (when)
                             (not (string-prefix-p " "                   ; OPEN 1 (not)
                                                   (buffer-name b)))
                             (not (member (buffer-name b)                ; OPEN 1 (not)
                                          buffer-jumper-exclude-buffers)))
                    b))                                                  ; CLOSE 2 (when, mapcar body)
                (buffer-list))))                                         ; CLOSE 1 (mapcar) CLOSE 1 (delq)

(defun my/ct--update-all-windows ()
  "Refresh every window's header, unless the tabline is disabled.
When disabled, no header is installed, so new windows stay blank."
  (when buffer-jumper-tabline-enable
    (my/ct--update-all-windows-1)))

(defun my/ct--update-all-windows-1 ()
  "Refresh tab data for every live window, and give each its own tabline header."
  (dolist (win (window-list))                                           ; OPEN 1 (dolist)
    (when (window-live-p win)                                           ; OPEN 1 (when)
      (my/ct--update-window win)
      (unless (window-parameter win 'my/tabline-header)
        (my/ct--install-window-header win)))))                          ; CLOSE 2 (when, dolist)

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 5 — Tab rendering (completely self-built)         ║
;; ╚══════════════════════════════════════════════════════════════╝

(defun my/ct--tab-label (buffer selected-p &optional rank)
  "Return a propertized tab label string for BUFFER.
SELECTED-P non-nil means this is the selected tab.
RANK is the buffer's 1-based MRU position; it selects the jump label."
  (let* ((bufname  (buffer-name buffer))
         (modified (and (buffer-modified-p buffer)                       ; OPEN 2 (let*, and)
                        (not (with-current-buffer buffer                 ; OPEN 1 (with-current-buffer)
                               (derived-mode-p 'vterm-mode)))))
         (prefix   (if modified                                          ; OPEN 1 (if)
                      (propertize "󰑧 " 'face 'my/ct-modified)
                    ""))                                                 ; CLOSE 1 (if)
         (jump     (buffer-jumper-label (or rank 1)))
         (jump-str (if (string-empty-p jump) "" (concat jump " ")))
         (label    (format " %s%s%s" jump-str prefix bufname)))                 ; OPEN 1 (format)
    (propertize label                                                  ; OPEN 1 (propertize)
                'face (if selected-p
                          'my/ct-tab-selected
                        'my/ct-tab-unselected))))                       ; CLOSE 2 (propertize, let*)

(defun my/ct--tab-face (selected-p)
  "Return the face for a tab.  SELECTED-P non-nil for the selected tab."
  (if selected-p 'my/ct-tab-selected 'my/ct-tab-unselected))

(defun my/ct--render-spec-string (window)
  "Return the spec bar for WINDOW as one string:
`█<count glyph>  LABEL  PROC:USER     LABEL  PROC:USER ...'.
The count glyph is the number of live buffers in the window's current group."
  (let* ((window (or window (selected-window)))
         (cur-buf (window-buffer window))
         (cur-group (car (my/tab-group-for-buffer cur-buf)))
         (groups (my/ct--render-groups window))
         (members (cl-remove-if-not #'buffer-live-p
                                    (cdr (assoc cur-group groups))))
         ;; This window's own buffer is leftmost (rank 1 on this bar); the rest keep
         ;; their GLOBAL MRU order.  A local copy: the shared list is never reordered.
         (bufs (cons cur-buf (remq cur-buf members)))
         (count-glyph (string-trim-left (my/ct--count-str (length bufs))))
         (tabs (let ((rank 0))
                 (mapcar (lambda (b)
                           (setq rank (1+ rank))
                           (my/ct--tab-text b rank))
                         bufs))))
    (when bufs
      (let* ((head  (concat "█" (string-trim-left (my/ct--count-str (length bufs))) "  "))
             (fit   (my/ct--fit-tabs head tabs (window-width window)))
             (bar   (my/ct--join-bar head fit)))
        ;; 1) Give the WHOLE bar the tabline background first, so no character
        ;;    (text or gap) falls through to the stock grey.
        ;; 2) Glyph segments keep their own faces on top of it.
        (add-face-text-property 0 (length bar)
                                '(:background "#2b2b2b" :foreground "#ff4400")
                                nil bar)
        bar))))

(defun my/ct--render-groups (window)
  "Return the group list for WINDOW in the shape `((GROUP BUFFERS...) ...)'.
Reads the same per-window data the rest of the tabline uses."
  (let* ((raw (my/ct--get-data window))
         (data (if (plist-get raw :mru) raw
                 (progn (my/ct--update-window window)
                        (my/ct--get-data window)))))
    (or (plist-get data :mru) (plist-get data :groups))))

(defun my/ct--render-tabbar (window)
  "Build the tab bar for WINDOW as a list of propertized strings (spec layout).
The whole bar gets the explicit #2b2b2b tabline background FIRST.  The glyph
segments keep their own faces on top, so no character falls through to the grey."
  (let ((text (my/ct--render-spec-string window)))
    (when text
      ;; 1) Base: the whole bar gets the #2b2b2b background as one plist.
      ;; 2) Designated faces laid over it: the count glyph gets `my/ct-group-icon'
      ;;    and the current (leftmost) tab gets `my/ct-tab-selected'.  Each span's
      ;;    face REPLACES the base there, so those characters keep their own colour.
      (let* ((bar (propertize (copy-sequence text) 'face
                              '(:background "#2b2b2b" :foreground "#ff4400")))
             (len (length bar)))
        ;; Count glyph: the character right after the leading block marker.
        (when (> len 1)
          (put-text-property 1 2 'face 'my/ct-group-icon bar))
        ;; Current tab: starts after the head (block + count glyph + 2 spaces).
        (let ((tab-start 4))
          (when (< tab-start len)
            (put-text-property tab-start len 'face 'my/ct-tab-selected bar)))
        (list bar)))))

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 6 — Group icon rendering                           ║
;; ╚══════════════════════════════════════════════════════════════╝

(defun my/ct--group-icon (&optional window)
  "Return the group icon segment string for WINDOW's buffer.
Format:        42 "
  (let ((win (or window (selected-window)))                              ; OPEN 1 (let)
        (buf (window-buffer (or window (selected-window)))))
    (when-let* ((groups  (my/tab-group-for-buffer buf))                ; OPEN 2 (when-let*, let*)
                (group   (car groups))
                (cat     (assoc group my/tab-group-categories))
                (icon    (cadr cat)))
      (let* ((line-str (format-mode-line '("%l") nil win))             ; OPEN 2 (let*, format-mode-line)
             (line-str (if (stringp line-str) line-str "?"))           ; OPEN 1 (if)
             (padded   (if (< (length line-str) 6)                    ; OPEN 2 (if, length)
                           (concat (make-string (- 6 (length line-str)) ?-) line-str)
                         line-str))                                     ; 6-char hyphen-padded ("----50")
             (face     'my/ct-group-icon))
        (concat                                                        ; OPEN 1 (concat)
         (propertize " "                       'face 'my/ct-group-icon)
         (propertize " "                       'face 'my/ct-group-icon)
         (propertize (format "%s " icon)  'face 'my/ct-group-icon)
         (propertize " "                       'face 'my/ct-group-icon)
         (propertize ""                    'face 'my/ct-group-separator)
         (propertize (format " %s " padded) 'face 'my/ct-group-linenumber)
         (propertize ""                   'face 'my/ct-group-linenumber))))))                              ; OPEN 1 (propertize) CLOSE 8

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 7 — Header-line :eval wrappers                    ║
;; ╚══════════════════════════════════════════════════════════════╝

;; Dynamic variable: bound during header-line :eval so called
;; functions know which window is being rendered.
(defvar my/ct--render-window nil)

(defun my/ct--resolve-window ()
  "Return the window whose header-line is being evaluated."
  (let ((buf (current-buffer))
        (sel (selected-window)))
    (if (eq buf (window-buffer sel))                                    ; OPEN 1 (if)
        sel
      (or (get-buffer-window buf 'visible) sel))))                      ; OPEN 1 (or) CLOSE 2 (if, let)

(defun my/ct--eval-tabbar ()
  ":eval wrapper: binds render-window, builds the tab bar."
  (let ((my/ct--render-window (my/ct--resolve-window)))                 ; OPEN 1 (let)
    (my/ct--render-tabbar my/ct--render-window)))                       ; CLOSE 1 (let)

(defun my/ct--eval-group-icon ()
  ":eval wrapper: binds render-window, builds the group icon."
  (let ((my/ct--render-window (my/ct--resolve-window)))                 ; OPEN 1 (let)
    (my/ct--group-icon my/ct--render-window)))                          ; CLOSE 1 (let)

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 8 — Tab cycling                                    ║
;; ╚══════════════════════════════════════════════════════════════╝

(defun my/ct--cycle (&optional backward)
  "Cycle to the next tab in the current window's MRU list.
With BACKWARD non-nil, cycle to the previous tab."
  (interactive "P")
  (let* ((win   (selected-window))
         (buf   (current-buffer))
         (group (car (my/tab-group-for-buffer buf)))
         (mru   (my/ct--mru win))
         (cell  (and group (assoc group mru)))
         (blist (and cell (cdr cell)))
         (pos   (and blist (cl-position buf blist))))
    (when (and blist pos (functionp #'switch-to-buffer))
      (let* ((len (length blist))
             (idx (if backward
                      (mod (1- pos) len)
                    (mod (1+ pos) len)))
             (next (nth idx blist)))
        (when (buffer-live-p next)
          (switch-to-buffer next t))))))

(defun my/tabline-forward ()
  "Cycle to the next tab."
  (interactive)
  (my/ct--cycle))

(defun my/tabline-backward ()
  "Cycle to the previous tab."
  (interactive)
  (my/ct--cycle t))

;; ── Keybindings: NOT defined here.  See keybinds.el. ───────
;; The tab keys (<M-tab>, C-<tab>, C-S-<iso-lefttab>) are bound in keybinds.el.

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 9 — Activation & hooks                             ║
;; ╚══════════════════════════════════════════════════════════════╝

;; ── Enable tabline minor mode (for keybindings) ────────
(buffer-jumper-apply-tabline-setting)

(defun my/ct--install-window-header (window)
  "Give WINDOW its own tabline header, built from WINDOW itself.
Each window gets a distinct header form (its own copy, not a shared global), so the
bar never has to guess which window it is drawing.  The form is also stored as the
window parameter `my/tabline-header' so it can be inspected and replaced per window."
  (let* ((form (list (list :eval (list 'my/ct--render-tabbar-for-window
                                       (list 'quote window)))))
         (fmt-var (or (and (boundp 'tabline-display-line-format)
                           (symbol-value 'tabline-display-line-format))
                      'header-line-format)))
    (set-window-parameter window 'my/tabline-header form)
    (with-selected-window window
      (set (make-local-variable fmt-var) form))
    form))

(defun my/ct--render-tabbar-for-window (window)
  "Header :eval target: render the spec bar for WINDOW (not a guessed window)."
  (when (window-live-p window)
    (my/ct--render-tabbar window)))

;; ── Window deletion cleanup ─────────────────────────────────
(add-hook 'window-deletions-functions
          (lambda (win)
            (set-window-parameter win 'my/tabline-data nil)))

;; ── Post-command live update ────────────────────────────────
(defun my/ct--force-update ()
  "Refresh tab data and redraw every window when the shared MRU changes."
  (when (and tabline-mode (not (minibufferp)))
    (my/ct--run-mru-hook)))

(add-hook 'post-command-hook #'my/ct--force-update)

;; ── Per-window headers on layout change (each new window gets its own copy) ──
(add-hook 'window-configuration-change-hook #'my/ct--update-all-windows)

;; ── Initial update ──────────────────────────────────────────
(my/ct--update-all-windows)
(force-window-update)

;; ╔══════════════════════════════════════════════════════════════╗
;; ║  SECTION 9 — Tab label (for tabline package fallback)  ║
;; ╚══════════════════════════════════════════════════════════════╝

;; Keep this function defined in case other code references it,
;; but it's NOT used by our v4 rendering (my/ct--tab-label replaces it).
(defun my/tabline-tab-label (tab)
  "Legacy tab label function — NOT used by v4 rendering."
  (let* ((buf (car tab))
         (bufname (buffer-name buf))
         (modified (buffer-modified-p buf))
         (prefix (if modified (propertize "󰑧 " 'face 'my/ct-modified) "")))
    (format " %s%s " prefix bufname)))

(provide 'buffer-jumper)
;; buffer-jumper.el ends here
