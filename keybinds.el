;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  keybinds.el — every key binding in the config lives in this file.
;;
;;  Rule: plugin and module files define functions; they do NOT bind keys.
;;  tests/keybinds-location-test.el fails on any binding made elsewhere.
;;
;;  Loaded LAST by init.el, after every module, so every map and function
;;  it refers to already exists.
;; =============================================================================

;; ── Completion: consult and embark (completion.el) ───────────────────────────
(global-set-key (kbd "M-y")   #'my/yank-clipboard)
(global-set-key (kbd "C-x b") #'consult-buffer)
(global-set-key (kbd "M-s g") #'consult-grep)
(global-set-key (kbd "M-s l") #'consult-line)
(global-set-key (kbd "M-s r") #'consult-ripgrep)
(global-set-key (kbd "M-s f") #'consult-find)
(global-set-key (kbd "C-;")   #'embark-act)

;; ── Ghostel compose buffer (ghostel/ghostfire.el) ────────────────────────────
;; C-c C-k (cancel) is reserved for buffer-delete, so it is not bound here.
(with-eval-after-load 'ghostfire
  (define-key my/ghostel-compose-mode-map (kbd "C-c C-c") #'my/ghostel-compose-send))

;; ── Ghostel passthrough keys (ghostel/ghostfire.el) ──────────────────────────
;; Keys ghostel must pass to Emacs instead of the terminal.
(with-eval-after-load 'ghostel
  (dolist (key '("C-c C-t" "C-c C-r" "C-c C-k" "M-g"
                 "C-c C-z" "C-c C-w" "C-c C-W" "C-c C-e" "C-c C-h"))
    (add-to-list 'ghostel-keymap-exceptions key)))

;; ── New ghostel terminal (ghostel/ghostfire.el) ──────────────────────────────
;; C-c C-t: open a new terminal.  Also a ghostel passthrough, so it works from
;; inside a terminal too.
(global-set-key (kbd "C-c C-t") #'my/ghostel-new)

;; ── Buffer kill (buffer-jumper/buffer-jumper.el) ─────────────────────────────
;; C-c C-k: kill this buffer with the stock `kill-buffer'.  Its own prompts are
;; the protection: it asks for the buffer name, extra-confirms unsaved changes
;; and live processes, and repopulates the window itself.  This key is also a
;; ghostel passthrough, so it works from inside a terminal too.
(global-set-key (kbd "C-c C-k") #'kill-buffer)

;; C-c C-l: the buffer picker (global MRU, labels, opens on the previous buffer).
(global-set-key (kbd "C-c C-l") #'buffer-jumper-pick)

;; smartwindow (smartwindow/smartwindow.el):
;;   C-c C-o  other window (splits and shows the alternate buffer when alone)
;;   C-c o    close window (the last window is kept)
(global-set-key (kbd "C-c C-o") #'smart-other-window)
(global-set-key (kbd "C-c o")   #'smart-close-window)

;; ── Ghostty CSI-u decoders ───────────────────────────────────────────────────
;; Ghostty (TERM=xterm-ghostty) sends modified keys as kitty CSI-u sequences.
;; Emacs has no built-in decoder for them, so the bytes leak into the buffer as
;; text (e.g. "5;5u") and no binding fires.  These decoders translate each
;; sequence into the same event its chord produces:
;;   C-i \e[105;5u -> ?\C-i (TAB, byte 9)      — matches (kbd "C-c C-i") => [3 9]
;;   C-j \e[106;5u -> ?\C-j (newline, byte 10) — matches (kbd "C-c C-j") => [3 10]
;;   M-j \e[106;3u -> M-j (meta modifier)       — matches (kbd "C-c M-j")
;;
;; CRITICAL: `input-decode-map' is TERMINAL-LOCAL.  The daemon loads this file with
;; no -nw TTY yet, so a plain define-key only lands on the daemon's own terminal.
;; Each later `emacsclient -nw' (or -t) connection creates a fresh terminal with a
;; fresh `input-decode-map' (4 default entries) that never sees these decoders —
;; which is why "5;5u" appeared in every buffer.  Install the decoders on the
;; CURRENT frame's terminal, and re-install on every new frame so each TTY client
;; gets them too (the same terminal-local pattern ghostel uses for its ESC filter).
;;
;; The hook MUST be `server-after-make-frame-hook', not `after-make-frame-functions':
;; the latter does not fire reliably for `emacsclient -nw' TTY frames, and it is
;; not guaranteed to have the new frame selected.  `server-after-make-frame-hook'
;; runs exactly when a client frame (incl. a TTY) is created AND selects it first,
;; so `input-decode-map' there is the client's own terminal-local map.
(defun my/install-csi-u-decoders (&optional frame)
  "Install the Ghostty CSI-u decoders on FRAME's terminal.
FRAME defaults to the selected frame.
`input-decode-map' is terminal-local, so the frame must be selected while the
keys are defined (the same terminal-local pattern ghostel uses for its ESC
filter)."
  (with-selected-frame (or frame (selected-frame))
    (define-key input-decode-map "\e[105;5u" (vector ?\C-i))
    (define-key input-decode-map "\e[106;5u" (vector ?\C-j))
    (define-key input-decode-map "\e[106;3u" (vector (+ ?j (ash 1 27))))
    ;; C-m (Ctrl+m).  In a terminal C-m is the same byte as RET (13); Ghostty
    ;; sends it as CSI-u \e[109;5u.  Decode to ?\C-m (13), which is what
    ;; (kbd "C-c C-m") produces, so the single binding below matches.  (User
    ;; accepted that C-c C-m is therefore indistinguishable from C-c RET.)
    (define-key input-decode-map "\e[109;5u" (vector ?\C-m))))

;; Install on the current terminal now (covers the daemon's own frame and any
;; frame present at load), and on every future client frame.
(my/install-csi-u-decoders)
(with-eval-after-load 'server
  (add-hook 'server-after-make-frame-hook #'my/install-csi-u-decoders))
;; Fallback for non-server GUI frames (e.g. a direct `emacs` without --daemon).
(add-hook 'after-make-frame-functions #'my/install-csi-u-decoders)

;; control+i inside a ghostel terminal sends a plain TAB, not CSI-u.  Emacs reports
;; C-i as control+i in some cases (a GUI frame, or a non-Ghostty terminal), and
;; ghostel's own workaround misses that form.  ghostel rebuilds
;; `ghostel-semi-char-mode-map' from scratch, so re-apply the binding after every
;; rebuild.  This depends on the function name `ghostel--rebuild-semi-char-keymap';
;; the test in broot/tests fails loudly if that changes.

;; M-y pastes the system clipboard in terminals too.  ghostel's own semi-char binding for M-y
;; is ghostel-yank-pop; rebind it, and re-apply after every map rebuild (same as C-i).
(defun my/ghostel--bind-m-y-clipboard (&rest _)
  "Bind M-y to `my/yank-clipboard' in the ghostel semi-char map."
  (when (boundp 'ghostel-semi-char-mode-map)
    (define-key ghostel-semi-char-mode-map (kbd "M-y") #'my/yank-clipboard)))

(defun my/ghostel--bind-ctrl-i-tab (&rest _)
  "Bind control+i to `my/ghostel-send-tab' in the ghostel semi-char map."
  (when (boundp 'ghostel-semi-char-mode-map)
    (define-key ghostel-semi-char-mode-map
                (vector (+ ?i (ash 1 26))) #'my/ghostel-send-tab)))

(with-eval-after-load 'ghostel
  (my/ghostel--bind-ctrl-i-tab)
  (my/ghostel--bind-m-y-clipboard)
  (advice-add 'ghostel--rebuild-semi-char-keymap :after #'my/ghostel--bind-m-y-clipboard)
  (advice-add 'ghostel--rebuild-semi-char-keymap :after #'my/ghostel--bind-ctrl-i-tab))

;; C-c C-i: toggle the oil buffer (oil-buffer/oil-buffer.el).  Inside an oil
;; buffer it quits it (confirming when edits are staged); anywhere else it
;; opens one for the current file's directory, else `default-directory'.
;; C-u prompts for a directory.  Not a passthrough key, so it works inside a
;; terminal too.
(global-set-key (kbd "C-c C-i") #'oil-buffer-toggle)

;; C-RET in an oil buffer: open the entry under point with xdg-open
;; (`oil-buffer-open-external', oil-buffer/oil-buffer.el), e.g. .blend files in
;; Blender instead of as raw bytes.  GUI frames only: most terminals send C-RET
;; as plain RET.  Evil normal/motion state gets the same key.
(with-eval-after-load 'oil-buffer
  (define-key oil-buffer-mode-map (kbd "C-<return>") #'oil-buffer-open-external)
  (with-eval-after-load 'evil
    (evil-define-key* '(normal motion) oil-buffer-mode-map
                      (kbd "C-<return>") #'oil-buffer-open-external)))

;; ── Bookmarks ──────────────────────────────────────────────────
;; C-c m: set a bookmark (bookmark-set; the old C-x r m).
;; C-c C-m: jump to a bookmark (consult-bookmark).  Both are chords
;; under the C-c prefix: `m' (109 ASCII) and `C-m' (13 / RET) are distinct keys.
;; The CSI-u decoder turns Ghostty's C-m into ?\C-m so C-c C-m matches in a
;; terminal (see my/install-csi-u-decoders).
(global-set-key (kbd "C-c m")   #'bookmark-set)
(global-set-key (kbd "C-c C-m") #'consult-bookmark)
;; avy text movement: C-c C-j jumps point to any visible text by typing a few characters.
;; Works inside terminals too.
;; C-c C-n: open a recently used file.  Uses consult's native `consult-recent-file'
;; (file preview + Marginalia annotations), not the plain `recentf-open'.  Not a
;; passthrough key, so it works in terminals too once ghostel no longer claims it
;; (its default is next-hyperlink).
(global-set-key (kbd "C-c C-n") #'consult-recent-file)
;; ghostel binds C-c C-n to ghostel-next-hyperlink in its own maps, which shadow the global
;; binding in a terminal.  Clear it there so recentf opens from terminals too.  ghostel
;; rebuilds `ghostel-semi-char-mode-map' from scratch, so re-clear after every rebuild
;; (see the control+i note above for the same pattern).
(defun my/ghostel--clear-c-c-n ()
  "Remove ghostel's C-c C-n binding so the global recentf binding shows through."
  (when (boundp 'ghostel-semi-char-mode-map)
    (define-key ghostel-semi-char-mode-map (kbd "C-c C-n") nil))
  (when (boundp 'ghostel-mode-map)
    (define-key ghostel-mode-map (kbd "C-c C-n") nil)))
(with-eval-after-load 'ghostel
  (my/ghostel--clear-c-c-n)
  (advice-add 'ghostel--rebuild-semi-char-keymap :after
              (lambda (&rest _) (my/ghostel--clear-c-c-n))))
(global-set-key (kbd "C-c C-j") #'avy-goto-char-timer)
;; ghostel binds C-c C-j to ghostel-semi-char-mode in its own mode map (its parent keymap).
;; That conflicts with avy, so clear it there and keep only the avy binding.
(with-eval-after-load 'ghostel
  (define-key ghostel-mode-map (kbd "C-c C-j") nil)
  (define-key ghostel-semi-char-mode-map (kbd "C-c C-j") #'avy-goto-char-timer))

;; Math preview (texpreview), under the C-c C-p prefix:
;;   C-c C-p m   turn the math viewer ON/OFF.  While on, it shows the render of
;;               whatever bounded math string the cursor is inside, following
;;               the cursor with no further keypresses.
;; These are the ONLY bindings for it -- C-c p is deliberately left free.
;; C-c C-p is `tex-print' in latex-mode, so the prefix is also placed in the
;; always-on override map below, which wins over every mode's own binding.
(define-prefix-command 'my/texpreview-map)
(global-set-key (kbd "C-c C-p") #'my/texpreview-map)
(define-key my/texpreview-map (kbd "m") #'texpreview-hover-mode)

;; C-c j: jump to a visible line by typing its statuscolumn gutter label.  This is
;; the restored statuscolumn label jump (sc-avy-goto-line); C-c C-j above is the
;; independent avy text jump.  C-c j is not a passthrough key.
(global-set-key (kbd "C-c j") #'sc-avy-goto-line)
(with-eval-after-load 'ghostel
  (define-key ghostel-semi-char-mode-map (kbd "C-c j") #'sc-avy-goto-line))

;; Inside the buffer picker (C-c C-l): C-d deletes the HIGHLIGHTED row, not the
;; current buffer.  Bound on the picker's own map, which is live only in the picker.
;; C-SPC marks/unmarks the highlighted row (Embark selection) and C-c C-a acts on
;; every marked row, so a batch kill is C-SPC C-SPC ... C-c C-a k.
(with-eval-after-load 'buffer-jumper
  (define-key buffer-jumper-picker-map (kbd "C-d")
              #'buffer-jumper-picker-delete-highlighted)
  (with-eval-after-load 'embark
    (define-key buffer-jumper-picker-map (kbd "C-SPC") #'embark-select)
    (define-key buffer-jumper-picker-map (kbd "C-c C-a") #'embark-act-all)))

;; C-c C-k, C-c C-t and C-c C-l must do what they say everywhere.  Some modes bind
;; them locally (compilation-mode -> kill-compilation; ghostel's C-c prefix ->
;; ghostel-copy-mode), and a local map shadows the global one.  This map is consulted
;; before every mode's own map, so these keys win.  It is always on: the picker has
;; its own delete key (C-d), so nothing needs to yield to it.
(defvar buffer-jumper-kill-override-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-k") #'kill-buffer)
    (define-key map (kbd "C-c C-t") #'my/ghostel-new)
    (define-key map (kbd "C-c C-l") #'buffer-jumper-pick)
    ;; C-c C-p is a prefix (tex-print in latex-mode), so bind the prefix
    ;; command AND its m binding here for the precedence to hold.
    (define-key map (kbd "C-c C-p") #'my/texpreview-map)
    (define-key map (kbd "C-c C-p m") #'texpreview-hover-mode)
    ;; smartwindow.  Several modes claim these: latex-mode binds C-c C-o to
    ;; latex-insert-block, org-mode to org-open-at-point, and tex-fold-mode
    ;; makes it a prefix.  A mode-local map shadows the global one, so both
    ;; keys live here to guarantee the smartwindow binding always wins.
    (define-key map (kbd "C-c C-o") #'smart-other-window)
    (define-key map (kbd "C-c o") #'smart-close-window)
    map)
  "Keymap giving these keys precedence over every mode's own binding:
C-c C-k, C-c C-t, C-c C-l, C-c C-p (and its m), C-c C-o and C-c o.")

(add-to-list 'emulation-mode-map-alists
             (list (cons t buffer-jumper-kill-override-map)))

(provide 'keybinds)
;;; keybinds.el ends here
