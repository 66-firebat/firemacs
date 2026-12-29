;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  ghostfire.el — Ghostel terminal emulator configuration for Firemacs
;;
;;  Features:
;;    - Indexed terminal spawning ("N   PID")
;;    - Mode-aware M-t dispatcher (broot → cd existing terminal, close broot)
;;    - Zoxide directory travel via consult + embark (formerly "eaterz")
;;    - Compose buffer (full Emacs editing → send to terminal)
;;    - Semi-char non-bound keys
;;
;;  Dependencies:
;;    ghostel (MELPA), consult, embark, vertico, zoxide
;; =============================================================================

(require 'cl-lib)
(require 'subscript-names)   ; "bash₂" instead of "bash<2>" on name clashes

;; Cross-module function referenced at run time by `my/ghostel-cd-from-broot'
;; (broot.el loads after this file in init.el; the handler guards with
;; `fboundp').  The declaration silences the byte-compiler and documents the
;; dependency.
(declare-function my/broot-sync-default-directory "broot/broot.el" (&optional buffer))
(declare-function ghostel-send-string "ghostel.el" (string))

;; ════════════════════════════════════════════════════════════════════════════
;; ── Working directory helper ───────────────────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; `default-directory' in a ghostel buffer can be stale — it reflects the
;; directory at launch time and may not update as the shell `cd`s around.
;; Ghostel tracks the live cwd via OSC 7 shell integration and exposes it
;; through `ghostel--get-pwd'.  This helper prefers the OSC 7 value and
;; falls back to `default-directory' when no OSC 7 has been received yet
;; (e.g., before the first shell prompt).

;; C-i (control+i) in a terminal must send a plain TAB.  Emacs reports C-i either as
;; the TAB byte or as control+i; ghostel's C0 workaround only catches the TAB form, so
;; control+i fell through to the CSI-u encoder and the shell received "\e[105;5u".
;; This sends the byte the shell expects.  Bound in keybinds.el.
;; Ghostel re-anchors the terminal window to the live cursor after every minibuffer exit.
;; avy reads its characters through the minibuffer, so in emacs (read-only) mode that
;; snapped point to the prompt before avy could take input.  Skip the re-anchor in emacs
;; mode: the user is moving the cursor there and must keep their position.
(defun my/ghostel--skip-anchor-in-emacs-mode (orig-fn &rest args)
  "Call ORIG-FN unless the current ghostel buffer is in emacs mode."
  (unless (and (derived-mode-p 'ghostel-mode) (eq ghostel--input-mode 'emacs))
    (apply orig-fn args)))

(with-eval-after-load 'ghostel
  (advice-add 'ghostel--minibuffer-exit :around #'my/ghostel--skip-anchor-in-emacs-mode)
  (advice-add 'ghostel--minibuffer-exit-maybe-leave :around #'my/ghostel--skip-anchor-in-emacs-mode))

(defun my/clipboard-text ()
  "Return the system clipboard text, or nil if it is empty.
Reads wl-paste directly.  In a terminal (-nw) Emacs under Wayland `gui-selection-value'
returns nil even when wl-paste has text, so it is only a fallback."
  (or (and (executable-find "wl-paste")
           (with-temp-buffer
             (when (zerop (call-process "wl-paste" nil t nil "--no-newline"))
               (let ((s (buffer-string)))
                 (and (not (string-empty-p s)) s)))))
      (let ((s (gui-selection-value)))
        (and s (not (string-empty-p s)) s))))

(defun my/yank-clipboard ()
  "Insert the system clipboard at point (wl-clipboard), not the kill ring."
  (interactive)
  (let ((text (my/clipboard-text)))
    (if text
        (insert-for-yank text)
      (user-error "Clipboard is empty"))))

(defun my/ghostel-send-tab ()
  "Send a plain TAB to the terminal (not the CSI-u form of control+i)."
  (interactive)
  (ghostel-send-string "\t"))

(defun my/ghostel-working-dir (&optional buf)
  "Return the live working directory for ghostel buffer BUF.
Uses `ghostel--get-pwd' (OSC 7 shell-integration tracking) when available;
falls back to the buffer's `default-directory' otherwise.

BUF defaults to the current buffer.  Returns nil if BUF is not in
`ghostel-mode' or has no `ghostel--term'."
  (with-current-buffer (or buf (current-buffer))
    (if (and (derived-mode-p 'ghostel-mode)
             (bound-and-true-p ghostel--term)
             (fboundp 'ghostel--get-pwd)
             (ghostel--get-pwd ghostel--term))
        (ghostel--get-pwd ghostel--term)
      default-directory)))

;; ════════════════════════════════════════════════════════════════════════════
;; ── Core ghostel configuration ─────────────────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════

(use-package ghostel
  ;; Broot/ranger kitty-graphics previews need both upstream fixes now on main:
  ;;   (1) the native PTY reports cell pixel geometry in TIOCSWINSZ (ghostel#675);
  ;;   (2) the file/temp-file image mediums are enabled by default (they are
  ;;       off in the v0.53.0 release, so broot's previews arrive via a medium
  ;;       ghostel otherwise rejects).
  ;; Installed via package-vc (not MELPA); pinned to the main tip commit.
  :vc (:url "https://github.com/dakra/ghostel"
       :lisp-dir "lisp"
       :rev "7531ba4d1f854923dce3eedd024d3f28fbca5931")
  :defer t
  :custom
  ;; The v0.53.0 release module also reports "0.53.0" but predates the fix,
  ;; so a download would silently install the unfixed binary.  Compile the
  ;; pinned source instead (zig is provided by the Nix config).
  (ghostel-module-auto-install 'compile)
  (ghostel-shell-integration t)        ;; auto-inject shell integration (OSC 7, OSC 133)
  (ghostel-scrollback-size nil)        ;; unlimited scrollback (like eat)
  (ghostel-initial-input-mode 'semi-char)) ;; same default input mode as eat

;; ════════════════════════════════════════════════════════════════════════════
;; ── Terminal Width Correction (statuscolumn) ────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; ghostel's --init-buffer reads window-max-chars-per-line which returns the
;; full window width including any line-prefix (used by statuscolumn).
;; This makes the terminal too wide — text wraps 7 characters early.
;;
;; ghostel--adjust-size reads the GLOBAL value of
;; window-adjust-process-window-size-function (via default-value), so a
;; buffer-local setq-local does nothing.  We set the global default to a
;; wrapper that checks for ghostel-mode and falls through otherwise.

(defun my/ghostel--line-prefix-width ()
  "Return the string-width of the buffer's line-prefix, or 0."
  (let ((lp (and (boundp 'line-prefix) line-prefix)))
    (if (and (stringp lp) (> (length lp) 0))
        (string-width lp)
      0)))

(defun my/ghostel-adjust-window-size (process windows)
  "Return terminal size (WIDTH . HEIGHT) accounting for statuscolumn."
  (condition-case nil
      (let ((window (car windows)))
        (when (window-live-p window)
          (with-current-buffer (window-buffer window)
            (when (derived-mode-p 'ghostel-mode)
              (let* ((mcl (window-max-chars-per-line window))
                     (lpw (my/ghostel--line-prefix-width))
                     (tw (max (- mcl lpw) 1)))
                (cons tw (window-text-height window)))))))
    (error nil)))

;; Ghostel reads the global default — set it globally and check mode inside.
(setq-default window-adjust-process-window-size-function
              (lambda (process windows)
                (or (my/ghostel-adjust-window-size process windows)
                    (window-adjust-process-window-size-smallest
                     process windows))))

;; ════════════════════════════════════════════════════════════════════════════
;; ── Indexed Terminal Spawning (M-t) ─────────────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; Buffers are named "<index><sep><label>" (e.g., "1  bash") where the label
;; is the name of the process currently running in the terminal — the shell
;; at rest, the foreground job's leader while one runs.  The lowest free
;; index is reused first.  Bound to M-t in keybinds.el.

(defvar-local my/ghostel--index nil
  "The index of this managed ghostel terminal (1, 2, 3, ...), or nil.
Kept here rather than in the buffer name, so the name can be just the label.")

(defun my/ghostel-next-available ()
  "Return the lowest unused ghostel index (1, 2, 3, ...).
Reads each buffer's `my/ghostel--index', not its name."
  (let ((used (delq nil (mapcar (lambda (b)
                                  (buffer-local-value 'my/ghostel--index b))
                                (buffer-list))))
        (i 1))
    (while (memq i used)
      (setq i (1+ i)))
    i))

(defconst my/ghostel-name-syncing-label "syncing..."
  "Placeholder label for a managed ghostel buffer whose process name is not
known yet.  The PID is never shown in buffer names; this placeholder is
swapped for the real process name as soon as it becomes readable.")

(defun my/ghostel-new (&optional dir)
  "Spawn a new ghostel terminal at the lowest available index.
Buffer is named \"<index><sep><label>\" where the label is the process
currently running in the terminal (see `my/ghostel-name-sep' and
`my/ghostel--fg-name').

The shell starts in `default-directory', or in DIR when DIR names an
existing directory.  If DIR is a file, its parent directory is used.
If DIR is nil or does not exist, `default-directory' is used silently."
  (interactive)
  (let* ((index (my/ghostel-next-available))
         (cwd (cond
               ((and dir
                     (let ((expanded (expand-file-name dir)))
                       (cond
                        ((file-directory-p expanded)
                         (file-name-as-directory expanded))
                        ((file-exists-p expanded)
                         (file-name-directory expanded))
                        (t nil)))))
               (t default-directory))))
    ;; Let ghostel create and display the terminal using its own default
    ;; buffer naming.  We rename immediately after — never bind
    ;; ghostel-buffer-name dynamically (crashes the native module).
    (let ((default-directory cwd))
      (ghostel t))
    ;; Name the buffer "<index><sep>syncing..." right away - the PID is
    ;; never shown.  The retrying relabel swaps the placeholder for the
    ;; actual process name as soon as it becomes readable.
    (setq-local my/ghostel--index index)
    (subscript-names-rename-buffer (my/ghostel--name index my/ghostel-name-syncing-label))
    ;; Then relabel "<index><sep>syncing..." to "<index><sep><process>";
    ;; retried so the very first spawn (fresh daemon, native module cold
    ;; start) works.
    (my/ghostel--schedule-relabel (current-buffer))
    ;; Force a resize to correct the initial terminal width for the
    ;; statuscolumn's line-prefix (ghostel--init-buffer uses
    ;; window-max-chars-per-line which doesn't account for it).
    (when (fboundp 'ghostel--adjust-size)
      (let ((win (get-buffer-window (current-buffer) t)))
        (when win
          (ghostel--adjust-size win t))))
    (current-buffer)))

;; ════════════════════════════════════════════════════════════════════════════
;; ── Dispatch — Mode-aware terminal handling ─────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; When M-t is pressed, the dispatcher checks the current buffer's mode
;; against `my/ghostel-new-dispatch-alist' and calls the associated handler.
;; Most contexts spawn a new terminal; the broot handler instead reuses the
;; most recently used one and closes the broot session.

(defvar my/ghostel-new-dispatch-alist
  '((broot-mode . my/ghostel-cd-from-broot))
  "Alist mapping major-mode symbols to M-t handler functions.
Each handler is called with no arguments and decides how to put the user
into a terminal: usually by calling `my/ghostel-new', but the broot handler
instead cds the most recently used terminal and closes the broot session.
The dispatcher uses `derived-mode-p', so entries match any mode derived
from the key symbol.")

(defun my/ghostel--mru-terminal-buffer ()
  "Return the most recently used live plain Ghostel terminal buffer.
`buffer-list' is ordered most-recently-used first.  Broot sessions are
excluded (\"plain\" terminals only: `broot-mode' derives from
`ghostel-mode'), and buffers whose terminal process is dead are skipped."
  (seq-find (lambda (buf)
              (with-current-buffer buf
                (and (derived-mode-p 'ghostel-mode)
                     (not (derived-mode-p 'broot-mode))
                     (bound-and-true-p ghostel--process)
                     (process-live-p ghostel--process))))
            (buffer-list)))

(defun my/ghostel-cd-from-broot ()
  "Reuse a Ghostel terminal at broot's current directory, then close broot.
Reads broot's live working directory via `my/broot-sync-default-directory'
(the same on-demand, procfs-based sync used by
`my/consult-ripgrep-with-jump'), sends `cd <dir> && clear' to the most
recently used plain Ghostel terminal and switches to it.  If no such
terminal exists, spawns one rooted at that directory with
`my/ghostel-new'.

Falls back to `default-directory' when broot's directory cannot be read
(with a warning when broot.el isn't loaded at all).  The broot session
buffer M-t was pressed in — and therefore its process — is killed
afterwards, so repeated M-t presses do not accumulate broot buffers."
  (interactive)
  (let* ((broot-buf (current-buffer))
         (dir (if (fboundp 'my/broot-sync-default-directory)
                  (my/broot-sync-default-directory)
                (display-warning
                 'ghostel
                 (concat "broot-mode detected but broot.el is not loaded; "
                         "using default-directory")
                 :warning)
                nil))
         (dir (or dir default-directory))
         (target (my/ghostel--mru-terminal-buffer)))
    (if target
        (progn
          (with-current-buffer target
            (ghostel-send-string
             (format "cd %s && clear\n" (shell-quote-argument dir))))
          (switch-to-buffer target))
      (my/ghostel-new dir))
    ;; Kill the broot session after switching away, so the window ends up
    ;; on the terminal.
    (when (buffer-live-p broot-buf)
      (kill-buffer broot-buf))))

(defcustom my/ghostel-kill-broot-on-spawn t
  "When non-nil, kill the broot buffer after spawning a ghostel terminal from it.
The new terminal inherits broot's current directory; disposing of the broot
session afterwards keeps repeated M-t presses from accumulating idle broot
buffers (and their processes).  If nil, the broot buffer is left alive
(buried behind the new terminal)."
  :type 'boolean
  :group 'ghostel)

(defun my/ghostel-new-from-broot ()
  "Spawn ghostel rooted at the directory broot is currently showing.
Reads broot's live working directory via `my/broot-sync-default-directory'
(the same on-demand, procfs-based sync used by
`my/consult-ripgrep-with-jump'), so the new terminal starts where broot is
rooted at the moment M-t is pressed.

If broot.el isn't loaded or the broot process directory can't be read,
warns and falls through to `my/ghostel-new' in `default-directory'.

When `my/ghostel-kill-broot-on-spawn' is non-nil (the default), the broot
session buffer — and therefore its broot process — is killed after the
terminal spawns."
  (let ((broot-buf (current-buffer)))
    (if (fboundp 'my/broot-sync-default-directory)
        (my/ghostel-new (or (my/broot-sync-default-directory)
                            default-directory))
      (display-warning
       'ghostel
       (concat "broot-mode detected but broot.el is not loaded; "
               "spawning in default-directory")
       :warning)
      (my/ghostel-new))
    (when (and my/ghostel-kill-broot-on-spawn
               (buffer-live-p broot-buf))
      (kill-buffer broot-buf))))

;; ════════════════════════════════════════════════════════════════════════════
;; ── Ghostel buffer list helpers ─────────────────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; Used by consult-buffer.el and keybinds.el.

(defun my/ghostel-buffer-list ()
  "Return all ghostel-mode buffers."
  (seq-filter (lambda (b)
                (with-current-buffer b (derived-mode-p 'ghostel-mode)))
              (buffer-list)))

(defun my/ghostel-spawn-at-index (index)
  "Create a new ghostel buffer with the given INDEX and return it.
Used by consult-buffer.el to spawn terminals from numeric input."
  (ghostel t)
  (setq-local my/ghostel--index index)
  (subscript-names-rename-buffer (my/ghostel--name index my/ghostel-name-syncing-label))
  ;; Relabel the fresh terminal (see `my/ghostel--schedule-relabel').
  (my/ghostel--schedule-relabel (current-buffer))
  (current-buffer))

;; ════════════════════════════════════════════════════════════════════════════
;; ── Ghostfire — Zoxide travel for ghostel terminals ─────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; Self-contained zoxide + consult + embark pipeline for directory jumping
;; inside ghostel terminal buffers (formerly "eaterz").  Bound to M-z via
;; `my/zoxide-travel-dispatch' in keybinds.el.
;; Does NOT depend on `zoxide.el' or `greaszy.el'.

;; ── Dependency guard ──────────────────────────────────────────────────────

(defun ghostfire--check-deps ()
  "Signal `user-error' if any required dependency for `ghostfire-travel' is missing."
  (unless ghostfire--executable
    (user-error "Ghostfire: `zoxide' binary not found on exec-path"))
  (unless (fboundp 'consult--read)
    (user-error "Ghostfire: consult is required — install it with `M-x package-install RET consult RET'"))
  (unless (featurep 'embark)
    (user-error "Ghostfire: embark is required — install it with `M-x package-install RET embark RET'"))
  (unless (featurep 'vertico)
    (user-error "Ghostfire: vertico is required — install it with `M-x package-install RET vertico RET'"))
  t)

;; ── Customization ─────────────────────────────────────────────────────────

(defcustom ghostfire-show-scores t
  "When non-nil, display the frecency score to the left of each path.
When nil, only the path is shown (scores are still used for ranking)."
  :type 'boolean
  :group 'ghostel)

(defcustom ghostfire-score-width 6
  "Width of the score field when displaying ghostfire results.
The score is right-justified within this width."
  :type 'integer
  :group 'ghostel)

(defcustom ghostfire-score-path-padding 4
  "Spaces between the score and the path in ghostfire results."
  :type 'integer
  :group 'ghostel)

(defcustom ghostfire-add-amount 5
  "Amount added to a directory's score on `ghostfire-embark-add'.
Passed as `--score' to `zoxide add'."
  :type 'integer
  :group 'ghostel)

(defcustom ghostfire-subtract-amount 5
  "Fixed amount subtracted on `ghostfire-embark-subtract'.
The directory is removed completely from zoxide (zoxide has no
native decrement operation)."
  :type 'integer
  :group 'ghostel)

;; ── Faces ─────────────────────────────────────────────────────────────────

(defface ghostfire-score-face
  '((t (:inherit font-lock-comment-face)))
  "Face for the frecency score in ghostfire results."
  :group 'ghostel)

;; ── Zoxide executable ─────────────────────────────────────────────────────

(defvar ghostfire--executable (executable-find "zoxide")
  "Cached path to the `zoxide' binary, set at load time.")

;; ── Zoxide process ────────────────────────────────────────────────────────

(defun ghostfire--run (async &rest args)
  "Run the `zoxide' command with ARGS.
If ASYNC is non-nil, launch asynchronously and return the process object.
Otherwise run synchronously and return stdout as a string, or nil on failure."
  (if async
      (apply #'start-process "ghostfire" "*ghostfire*" ghostfire--executable args)
    (with-temp-buffer
      (if (equal 0 (apply #'call-process ghostfire--executable nil t nil args))
          (buffer-string)
        (append-to-buffer "*ghostfire*" (point-min) (point-max))
        (warn "Ghostfire: zoxide error (see buffer *ghostfire* for details)")
        nil))))

;; ── Score parsing & display ─────────────────────────────────────────────

(defun ghostfire-parse-score-line (line)
  "Parse a single LINE from `zoxide query -ls' into (SCORE . PATH)."
  (let ((trimmed (string-trim line)))
    (when (string-match (rx (group (+ (or digit ?.)))
                            " "
                            (group (+ any)))
                        trimmed)
      (cons (string-to-number (match-string 1 trimmed))
            (string-trim (match-string 2 trimmed))))))

(defun ghostfire-format-entry (score path &optional score-width padding)
  "Format a ghostfire entry with SCORE right-justified before PATH.
When `ghostfire-show-scores' is nil, only the path is returned.
SCORE-WIDTH controls the score field width (default `ghostfire-score-width').
PADDING is the number of spaces between score and path."
  (if (not ghostfire-show-scores)
      path
    (let* ((sw (or score-width ghostfire-score-width))
           (pad (or padding ghostfire-score-path-padding))
           (score-str (format (format "%%%d.1f" sw) score)))
      (concat
       (propertize score-str 'face 'ghostfire-score-face)
       (make-string pad ?\s)
       path))))

(defun ghostfire-consult-format (line)
  "Format a raw LINE from `zoxide query -ls' for consult display.
Returns a propertized string with `ghostfire-score' and `ghostfire-path'
text properties, or nil if LINE can't be parsed."
  (pcase (ghostfire-parse-score-line line)
    (`(,score . ,path)
     (propertize (ghostfire-format-entry score path)
                 'ghostfire-score score
                 'ghostfire-path path))
    (_ nil)))

(defun ghostfire-consult-builder (input)
  "Build command line for `zoxide query -ls' from INPUT.
Returns a command list or nil.
Splits INPUT on whitespace for multi-keyword matching."
  (if (or (not input) (string-empty-p input))
      (list ghostfire--executable "query" "-ls")
    (apply #'list ghostfire--executable "query" "-ls" (split-string input))))

;; ── Consult async pipeline ────────────────────────────────────────────────

(defun ghostfire--async-wrap (async)
  "Wrap ASYNC function for ghostfire consult pipeline.
Adds an indicator spinner and refresh-on-input behaviour via
`consult--async-pipeline'."
  (consult--async-pipeline
   async
   (consult--async-indicator)
   (consult--async-refresh)))

;; ── Keymap ────────────────────────────────────────────────────────────────

(defvar-keymap ghostfire-consult-map
  :doc "Additional keybindings for the ghostfire travel minibuffer.
C-i boosts the frecency score of the selected directory.
C-d removes the selected directory from zoxide."
  "C-i" #'ghostfire-embark-add
  "C-d" #'ghostfire-embark-subtract)

;; ── Embark actions ────────────────────────────────────────────────────────

(defun ghostfire--embark-extract-path (&optional candidate)
  "Extract the path from a vertico candidate.
If CANDIDATE is provided, strip its score prefix.  Otherwise read from
`vertico--candidate', tofu-strip, and parse."
  (unless candidate
    (setq candidate (vertico--candidate))
    (when (and candidate (fboundp 'consult--tofu-strip))
      (setq candidate (consult--tofu-strip candidate))))
  (or (cdr (ghostfire-parse-score-line candidate)) candidate))

(defun ghostfire--embark-refresh ()
  "Re-query zoxide and replace `vertico--candidates' in place.
Uses the current minibuffer input as the query filter."
  (let* ((input (minibuffer-contents-no-properties))
         (args (if (or (not input) (string-empty-p input))
                   '("query" "-ls")
                 `("query" "-ls" ,input)))
         (raw (apply #'ghostfire--run nil args))
         (lines (and raw (remove "" (split-string raw "\n" t))))
         (new-candidates (delq nil (mapcar #'ghostfire-consult-format lines))))
    (when (and (boundp 'vertico--candidates) vertico--candidates)
      (setq vertico--candidates new-candidates
            vertico--total (length vertico--candidates))
      (if (zerop vertico--total)
          (setq vertico--index -1)
        (when (>= vertico--index vertico--total)
          (setq vertico--index (max 0 (1- vertico--total)))))
      (vertico--prompt-selection)
      (vertico--display-count)
      (vertico--display-candidates (vertico--arrange-candidates)))))

(defun ghostfire-embark-add (&optional candidate)
  "Boost the frecency score of the selected zoxide directory.
Runs `zoxide add --score N <path>' where N is `ghostfire-add-amount'."
  (interactive)
  (setq candidate (ghostfire--embark-extract-path candidate))
  (when candidate
    (ghostfire--run nil "add" "--score"
                    (number-to-string ghostfire-add-amount) candidate)
    (ghostfire--embark-refresh)
    (message "Ghostfire: %s +%d" candidate ghostfire-add-amount))
  candidate)

(defun ghostfire-embark-subtract (&optional candidate)
  "Remove the selected directory from the zoxide database.
Runs `zoxide remove <path>'.  Note: zoxide does not support a native
'decrement' operation, so the entry is fully removed."
  (interactive)
  (setq candidate (ghostfire--embark-extract-path candidate))
  (when candidate
    (ghostfire--run nil "remove" candidate)
    (ghostfire--embark-refresh)
    (message "Ghostfire: %s removed" candidate))
  candidate)

;; ── Embark keymap registration ────────────────────────────────────────────

(with-eval-after-load 'embark
  (defvar-keymap ghostfire-embark-path-map
    :doc "Keymap for embark actions on ghostfire-path candidates."
    :parent embark-general-map
    "+" #'ghostfire-embark-add
    "-" #'ghostfire-embark-subtract)

  (add-to-list 'embark-keymap-alist '(ghostfire-path . ghostfire-embark-path-map)))

;; ── Main entry point ──────────────────────────────────────────────────────

(defun ghostfire-travel ()
  "Select a zoxide directory and cd to it in the current ghostel terminal.
Queries the zoxide database via consult's async completion, showing
frecency scores.  On selection, sends `cd <dir> && clear' to the
shell process of the current ghostel terminal.

Requires consult, embark, and vertico.  The `zoxide' binary must be
on `exec-path'.  Signals `user-error' if any dependency is missing.

This function assumes the caller has already verified we are in a
ghostel terminal buffer (the dispatcher guarantees this)."
  (interactive)
  (ghostfire--check-deps)
  (let* ((origin-buffer (current-buffer))
         (candidate
          (consult--read
           (consult--process-collection #'ghostfire-consult-builder
             :transform (consult--async-map #'ghostfire-consult-format))
           :async-wrap #'ghostfire--async-wrap
           :keymap ghostfire-consult-map
           :prompt "󰡦 : "
           :category 'ghostfire-path
           :require-match t
           :sort nil
           :lookup (lambda (selected &rest _)
                     (when selected
                       (or (cdr (ghostfire-parse-score-line selected))
                           selected))))))
    (when (and candidate (buffer-live-p origin-buffer))
      (with-current-buffer origin-buffer
        (if (and (boundp 'ghostel--process) ghostel--process
                 (process-live-p ghostel--process))
            (progn
              (ghostel-send-string (format "cd %s && clear\n" candidate))
              (message " : %s" candidate))
          (user-error "Ghostfire: no active process in this ghostel terminal"))))
    candidate))

;; ════════════════════════════════════════════════════════════════════════════
;; ── Compose Buffer ──────────────────────────────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; Full Emacs buffer for typing into ghostel.  C-c C-c sends, C-c C-k cancels.

(defvar-local my/ghostel-compose-source nil
  "Buffer of the ghostel terminal this compose buffer belongs to.")

(define-minor-mode my/ghostel-compose-mode
  "Minor mode for composing text to send to a ghostel terminal.

Keybindings:
  C-c C-c  — Send text to ghostel and close
  (C-c C-k cancel: disabled; key reserved for buffer delete)"
  :lighter " "
  ;; Bindings (C-c C-c send; C-c C-k reserved): keybinds.el
  :keymap (make-sparse-keymap)
  (when my/ghostel-compose-mode
    (setq header-line-format
          " Compose text — C-c C-c to send")))

(defun my/ghostel-compose ()
  "Open a compose buffer to write text for the current ghostel terminal.
If called from a visual selection, captures the selected text into
the compose buffer.  Otherwise starts empty.

Type your text with full Emacs editing, then:
  C-c C-c  — Send to ghostel and close
  (cancel key C-c C-k is disabled; reserved for buffer delete)"
  (interactive)
  (unless (derived-mode-p 'ghostel-mode)
    (user-error "Not in a ghostel terminal buffer"))
  (let* ((source-buf (current-buffer))
         ;; Native: capture the active region, if any.
         (selected (when (use-region-p)
                     (buffer-substring-no-properties
                      (region-beginning) (region-end)))))
    (switch-to-buffer (get-buffer-create "*ghostel-compose*"))
    (unless (zerop (buffer-size))
      (erase-buffer))
    (when selected
      (insert selected))
    (text-mode)
    (setq my/ghostel-compose-source source-buf)
    (my/ghostel-compose-mode 1)))

(defun my/ghostel-compose-send ()
  "Send the compose buffer text to the ghostel terminal and close."
  (interactive)
  (let* ((new-text (buffer-string))
         ;; Clear existing shell input (C-u in readline) then insert new text
         (text (concat "\C-u" new-text "\n"))
         (source my/ghostel-compose-source)
         (compose-buf (current-buffer)))
    ;; Switch to ghostel buffer and send
    (when (buffer-live-p source)
      (switch-to-buffer source)
      (when (and (derived-mode-p 'ghostel-mode)
                 (fboundp 'ghostel-send-string))
        (ghostel-send-string text)))
    ;; Clean up compose buffer
    (when (buffer-live-p compose-buf)
      (kill-buffer compose-buf))))

(defun my/ghostel-compose-cancel ()
  "Cancel composing and close the buffer."
  (interactive)
  (let ((source my/ghostel-compose-source))
    (if (and source (buffer-live-p source))
        (switch-to-buffer source)
      (switch-to-buffer (other-buffer)))
    (when (buffer-live-p (get-buffer "*ghostel-compose*"))
      (kill-buffer (get-buffer "*ghostel-compose*")))
    ))

;; ════════════════════════════════════════════════════════════════════════════
;; ── Semi-char non-bound keys ────────────────────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; Tell ghostel to let these Alt- chords pass through to Emacs in semi-char
;; mode.  Ghostel uses `ghostel-keymap-exceptions' (a list of key strings)
;; and `ghostel--rebuild-semi-char-keymap' to regenerate the keymap — unlike
;; eat which used vectors and direct keymap manipulation.

(with-eval-after-load 'ghostel
  ;; Passthrough keys: keybinds.el (ghostel-keymap-exceptions)
  (when (fboundp 'ghostel--rebuild-semi-char-keymap)
    (ghostel--rebuild-semi-char-keymap)))
;; ════════════════════════════════════════════════════════════════════════════
;; ── Live process-name buffer labels ─────────────────────────────────────────
;; ════════════════════════════════════════════════════════════════════════════
;; Managed ghostel buffer names are "<index><sep><label>", e.g. "1  bash":
;; the label is the name of the process currently running in the terminal —
;; the shell at rest, the foreground job's leader while one runs.  Updates
;; are event-driven off ghostel's OSC 133 command-lifecycle hooks (plus a
;; deferred relabel at spawn via `ghostel-mode-hook'); no polling by default.

(defcustom my/ghostel-name-read-delay 0.1
  "Seconds to wait after an OSC 133 command-start marker before reading the
foreground process.  The marker fires in the shell's preexec hook, before the
child process exists."
  :type 'number
  :group 'ghostel)

(defcustom my/ghostel-name-fallback-poll-interval nil
  "Optional fallback polling interval in seconds for shells without OSC 133
integration (plain sh, remote TRAMP without tramp shell integration).
nil (default) disables the poll; the OSC 133 hooks cover bash/zsh/fish/nu.
Changing this variable only takes effect after reloading ghostfire.el."
  :type '(choice (const :tag "Off" nil) number)
  :group 'ghostel)

(defcustom my/ghostel-name-chase-duration 3.0
  "Maximum seconds to keep re-reading a buffer's label after a suspected
foreground-process change.  The chase stops early once the label is stable
across consecutive reads, so a quick command settles in well under this cap."
  :type 'number
  :group 'ghostel)

(defcustom my/ghostel-name-chase-interval 0.25
  "Seconds between re-reads during the bounded label chase.
Lower values settle faster but read /proc more often; higher values cost less
but take longer to observe a foreground change."
  :type 'number
  :group 'ghostel)

(defconst my/ghostel-name-chase-stable-reads 2
  "Consecutive unchanged reads required to end the chase early.
Two reads means a single transient flip (pi -> bash -> pi) is observed and
settles back, rather than the chase stopping on the mid-transition value.")

(defconst my/ghostel-name-sep (concat " " (char-to-string #xE0B9) " ")
  "Separator between the index and the label in managed ghostel buffer names.
Byte-identical to the legacy \"<index><sep><PID>\" naming scheme (space +
U+E0B9 + space), so prefix scans and live terminals stay consistent.")


(require 'rx)

(defun my/ghostel--name (_index label)
  "Return the buffer name for a managed ghostel terminal showing LABEL.
The name is just the label.  The index is kept in `my/ghostel--index', not here."
  label)

(defun my/ghostel--managed-buffer-p (buffer)
  "Return non-nil when BUFFER is a managed ghostel terminal (has an index)."
  (and (buffer-live-p buffer)
       (buffer-local-value 'my/ghostel--index buffer)
       t))

(defun my/ghostel--buffer-index (buffer)
  "Return the index stored on managed ghostel BUFFER."
  (buffer-local-value 'my/ghostel--index buffer))

(defun my/ghostel--anchor-pid (buffer)
  "Return the anchor process PID for ghostel BUFFER (its terminal child)."
  (and (buffer-live-p buffer)
       (buffer-local-value 'ghostel--pid buffer)))

(defun my/ghostel--read-comm (pid)
  "Return the comm of PID read from /proc, or nil when unavailable."
  (let ((file (format "/proc/%s/comm" pid)))
    (when (and (numberp pid) (> pid 0) (file-readable-p file))
      (with-temp-buffer
        (insert-file-contents file)
        (string-trim (buffer-string))))))

(defun my/ghostel--tpgid (pid)
  "Return the foreground process-group id of PID's controlling terminal.
Reads field 8 of /proc/PID/stat.  The comm field (in parens) may itself
contain spaces and parens, so everything through the LAST ')' is discarded
before tokenizing."
  (let ((file (format "/proc/%s/stat" pid)))
    (when (and (numberp pid) (> pid 0) (file-readable-p file))
      (with-temp-buffer
        (insert-file-contents file)
        (let* ((text (buffer-string))
               ;; Position just past the last ')' (end of the comm field).
               (pos (and text (let ((p 0) (end nil))
                                (while (string-match ")" text p)
                                  (setq end (match-end 0)
                                        p (match-end 0)))
                                end)))
               (tail (and pos (substring text pos)))
               (tpgid (and tail (nth 5 (split-string tail)))))
          (and tpgid (string-to-number tpgid)))))))

(defun my/ghostel--fg-name (&optional buffer)
  "Return the name of the process running in the foreground of BUFFER.
BUFFER defaults to the current buffer.  Chain: the foreground group
leader's comm -> the terminal child's own comm (the shell at rest) -> nil.
A leading '-' (login-shell comm) is stripped."
  (let* ((buf (or buffer (current-buffer)))
         (anchor (my/ghostel--anchor-pid buf))
         (fg (and anchor (my/ghostel--tpgid anchor)))
         (name (or (and fg (my/ghostel--read-comm fg))
                   (my/ghostel--read-comm anchor))))
    (when name
      (string-trim-left name "-"))))

(defun my/ghostel--apply-name (buffer name)
  "Rename managed BUFFER to \"INDEX<sep>NAME\" when the label differs."
  (when (and buffer (buffer-live-p buffer)
             (my/ghostel--managed-buffer-p buffer))
    (let ((want (my/ghostel--name (my/ghostel--buffer-index buffer) name)))
      ;; A clash with another terminal running the same program is resolved
      ;; with a subscript ("bash₂") rather than Emacs' "<2>"; see
      ;; subscript-names.el.  The buffer keeps a subscripted name it already
      ;; holds, so the frequent relabels do not shift its number.
      (unless (equal want (buffer-name buffer))
        (subscript-names-rename-buffer want buffer)))))

(defun my/ghostel--refresh-name (buffer)
  "Refresh BUFFER's label from its current foreground process.
Return the label read (even when it did not change), or nil when no
process name could be read yet."
  (when (and buffer (buffer-live-p buffer)
             (my/ghostel--managed-buffer-p buffer))
    (when-let* ((name (my/ghostel--fg-name buffer)))
      (my/ghostel--apply-name buffer name)
      name)))

(defun my/ghostel-rename-all ()
  "Refresh the process-name label of every managed ghostel buffer."
  (interactive)
  (dolist (buf (my/ghostel-buffer-list))
    (my/ghostel--refresh-name buf)))

;; ── Subscript names for ghostel's own naming ───────────────────────────
;; Every ghostel buffer whose name clashes with another uses a subscript
;; ("*ghostel*₂", "htop₂"), not Emacs' "<2>".  ghostfire's own renames above go
;; through `subscript-names-rename-buffer'; ghostel itself still produces
;; "NAME<N>" in two places, converted here right after it does:
;;
;;   `ghostel--create'          - every new terminal (generate-new-buffer, plus
;;                                the "%s<%d>" names from `ghostel--start' /
;;                                `ghostel-create'; also bookmark and desktop
;;                                restore).  `ghostel-create' records
;;                                (buffer-name) as the managed name only AFTER
;;                                this returns, so it records the subscript form.
;;   `ghostel--rename-managed'  - title-driven renames (rename-buffer ... t).
;;                                The managed name is updated too, otherwise
;;                                ghostel would think the user renamed the
;;                                buffer by hand and stop tracking the title.

(defun my/ghostel--subscript-created (buffer)
  "Give the new ghostel BUFFER a subscript name instead of \"<N>\".
Advice (:filter-return) for `ghostel--create'; returns BUFFER."
  (when (buffer-live-p buffer)
    (subscript-names-normalize-buffer buffer))
  buffer)

(defun my/ghostel--subscript-managed-rename (&rest _)
  "After a ghostel title rename, turn a \"<N>\" suffix into a subscript.
Advice (:after) for `ghostel--rename-managed', which runs in the terminal."
  (let ((before (buffer-name)))
    (unless (equal before (subscript-names-normalize-buffer))
      (when (boundp 'ghostel--managed-buffer-name)
        (setq ghostel--managed-buffer-name (buffer-name))))))

(with-eval-after-load 'ghostel
  (advice-add 'ghostel--create :filter-return #'my/ghostel--subscript-created)
  (advice-add 'ghostel--rename-managed :after #'my/ghostel--subscript-managed-rename))

;; ── Hooks ──────────────────────────────────────────────────────────────

(defun my/ghostel--schedule-relabel (buffer &optional delay attempts)
  "Relabel managed BUFFER, retrying until a process name is readable.
The mode hook fires during buffer creation — before the spawn functions
rename the buffer to \"<index><sep><PID>\" — and the very first spawn of a
fresh daemon races the native spawn / module cold start, so a failed
attempt re-arms with backoff.  Stops after ATTEMPTS total tries (default
10) or as soon as a label is read."
  (let ((delay (or delay 0.05))
        (attempts (or attempts 10)))
    (run-at-time delay nil
                 (lambda ()
                   (when (buffer-live-p buffer)
                     (unless (my/ghostel--refresh-name buffer)
                       (when (> attempts 1)
                         (my/ghostel--schedule-relabel
                          buffer (+ delay 0.1) (1- attempts)))))))))

(defun my/ghostel--on-mode-activate ()
  "Relabel a freshly created ghostel buffer once it is managed.
The mode hook fires during buffer creation, before the spawn functions
rename the buffer to \"<index><sep><PID>\"; the retrying relabel lets that
rename land first and covers the async first-spawn race."
  (my/ghostel--schedule-relabel (current-buffer)))

(defun my/ghostel--chase-name (buffer &optional start stable-count)
  "Re-read BUFFER's foreground label until stable or the chase budget is spent.
START is the float-time at which the chase began (defaults to now).
STABLE-COUNT is the number of consecutive unchanged reads already observed.
Stops early when the label is unchanged across
`my/ghostel-name-chase-stable-reads' consecutive reads, or when
`my/ghostel-name-chase-duration' has elapsed.  Each iteration re-reads
`my/ghostel--refresh-name' and re-arms at `my/ghostel-name-chase-interval'.
This is the poll-on-change safety net: a transient foreground flip (pi ->
bash -> pi) is watched and settles back, then the chase stops entirely so no
timer runs while the label is stable."
  (let* ((start        (or start (float-time)))
         (before       (buffer-name buffer))
         (now          (float-time)))
    (when (and (buffer-live-p buffer)
               (< (- now start) my/ghostel-name-chase-duration))
      (my/ghostel--refresh-name buffer)
      (let ((after (buffer-name buffer)))
        (if (equal before after)
            (if (>= (1+ (or stable-count 0))
                    my/ghostel-name-chase-stable-reads)
                nil ; stable enough — stop polling
              (run-at-time my/ghostel-name-chase-interval nil
                           #'my/ghostel--chase-name
                           buffer start (1+ (or stable-count 0))))
          ;; Label changed — reset the stable counter and keep watching.
          (run-at-time my/ghostel-name-chase-interval nil
                       #'my/ghostel--chase-name buffer start 0))))))

(defun my/ghostel--on-command-start (buffer)
  "Arm the label chase after an OSC 133 command-start marker.
The marker fires before the child is forked; the first read is still deferred
by `my/ghostel-name-read-delay', after which the bounded chase keeps re-reading
until the foreground label settles."
  (run-at-time my/ghostel-name-read-delay nil
               (lambda () (my/ghostel--chase-name buffer))))

(defun my/ghostel--on-command-finish (buffer _exit-status)
  "Arm the label chase after an OSC 133 command-finish marker.
The foreground process is (again) the shell here, but inside a full-screen TUI
the marker may be delayed or the foreground may change again, so the chase
re-reads until stable rather than trusting a single sample."
  (run-at-time 0 nil
               (lambda () (my/ghostel--chase-name buffer))))

;; The hook variables live in ghostel-shell.el, which ghostel.el requires
;; eagerly — but the package itself is deferred, so attach on load.
(with-eval-after-load 'ghostel
  (add-hook 'ghostel-mode-hook #'my/ghostel--on-mode-activate)
  (add-hook 'ghostel-command-start-functions  #'my/ghostel--on-command-start)
  (add-hook 'ghostel-command-finish-functions #'my/ghostel--on-command-finish))

;; ── Optional fallback poll (default off) ───────────────────────────────
;; Timer started once at load from the defcustom value; changing
;; `my/ghostel-name-fallback-poll-interval' requires a reload.

(defun my/ghostel--fallback-poll ()
  "Refresh visible managed ghostel buffers; body of the fallback poll timer."
  (when my/ghostel-name-fallback-poll-interval
    (dolist (buf (my/ghostel-buffer-list))
      (when (and (my/ghostel--managed-buffer-p buf)
                 (get-buffer-window buf 'visible))
        (my/ghostel--refresh-name buf)))))

(when my/ghostel-name-fallback-poll-interval
  (run-with-timer my/ghostel-name-fallback-poll-interval
                  my/ghostel-name-fallback-poll-interval
                  #'my/ghostel--fallback-poll))

(provide 'ghostfire)
;; ghostfire.el ends here
