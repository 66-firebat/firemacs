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
;; C-c C-k: confirm, kill this buffer (and its process for a terminal), then
;; show the previous buffer.  This key is also a ghostel passthrough, so it
;; works from inside a terminal too.
(global-set-key (kbd "C-c C-k") #'buffer-jumper-kill)

;; C-c C-l: the buffer picker (global MRU, labels, opens on the previous buffer).
(global-set-key (kbd "C-c C-l") #'buffer-jumper-pick)

;; C-c C-o: window prefix (smartwindow/smartwindow.el).
;;   C-c C-o o  other window (splits and shows the alternate buffer when alone)
;;   C-c C-o c  close window (the last window is kept)
(defvar my/smartwindow-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "o") #'smart-other-window)
    (define-key map (kbd "c") #'smart-close-window)
    map)
  "Keys under the C-c C-o window prefix.")
(global-set-key (kbd "C-c C-o") my/smartwindow-map)

;; control+i inside a ghostel terminal sends a plain TAB, not CSI-u.  Emacs reports
;; C-i as control+i in some cases, and ghostel's own workaround misses that form.
;; ghostel rebuilds `ghostel-semi-char-mode-map' from scratch (a fresh keymap, filled
;; from ghostel-keymap-exceptions), so a one-time define-key is wiped on the next
;; rebuild.  Re-apply the binding after every rebuild instead.  This depends on the
;; function name `ghostel--rebuild-semi-char-keymap'; the test in broot/tests fails
;; loudly if that changes.
;; Ghostty sends C-i as the kitty CSI-u sequence \e[105;5u.  Emacs has no decoder for
;; it, so the bytes leak into the buffer as the text "5;5u" and no binding fires.
;; Decode it into the control+i event, which my/ghostel-send-tab then handles.
(define-key input-decode-map "\e[105;5u" (vector (+ ?i (ash 1 26))))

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

;; C-c C-i: broot file manager toggle (broot/broot.el).  Not a passthrough key, so
;; it works inside a terminal too: it opens broot, or closes it and cds the terminal.
(global-set-key (kbd "C-c C-i") #'my/broot-default-directory)
;; The same chord, when ghostty's C-i has been decoded to control+i (see the input-decode-map
;; line above).  Without this, C-c C-i resolves to nothing once the decoder is active.
(global-set-key (vector 3 (+ ?i (ash 1 26))) #'my/broot-default-directory)

;; avy text movement: C-c C-j jumps point to any visible text by typing a few characters.
;; Works inside terminals too.
;; C-c C-n: open a recently used file (recentf).  Not a passthrough key, so it works in
;; terminals too only once ghostel no longer claims it (its default was next-hyperlink).
(global-set-key (kbd "C-c C-n") #'recentf-open)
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

;; Statuscolumn jump: C-c M-j arms sc-avy-goto-line; type a label to move point to its line.
;; Ghostty sends M-j as CSI-u \e[106;3u, which Emacs does not decode, so the decoder maps it
;; to the M-j event first (same fix as C-i).
(define-key input-decode-map "\e[106;3u" (vector (+ ?j (ash 1 27))))
;; Ghostty sends C-j as CSI-u \e[106;5u.  Without a decoder the sequence leaks into the buffer as
;; text, so C-c C-j never reaches avy in a terminal.  Decode it to control+j.
(define-key input-decode-map "\e[106;5u" (vector ?\C-j))
(global-set-key (kbd "C-c M-j") #'sc-avy-goto-line)
(with-eval-after-load 'ghostel
  (define-key ghostel-semi-char-mode-map (kbd "C-c M-j") #'sc-avy-goto-line)
  (define-key ghostel-semi-char-mode-map (vector 3 (+ ?j (ash 1 27))) #'sc-avy-goto-line))

;; Inside the buffer picker (C-c C-l): C-c C-d deletes the HIGHLIGHTED row, not the
;; current buffer.  Bound on the picker's own map, which is live only in the picker.
(with-eval-after-load 'buffer-jumper
  (define-key buffer-jumper-picker-map (kbd "C-c C-d")
              #'buffer-jumper-picker-delete-highlighted))

;; C-c C-k, C-c C-t and C-c C-l must do what they say everywhere.  Some modes bind
;; them locally (compilation-mode -> kill-compilation; ghostel's C-c prefix ->
;; ghostel-copy-mode), and a local map shadows the global one.  This map is consulted
;; before every mode's own map, so these keys win.  It is always on: the picker has
;; its own delete key (C-c C-d), so nothing needs to yield to it.
(defvar buffer-jumper-kill-override-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-k") #'buffer-jumper-kill)
    (define-key map (kbd "C-c C-t") #'my/ghostel-new)
    (define-key map (kbd "C-c C-l") #'buffer-jumper-pick)
    map)
  "Keymap that gives C-c C-k, C-c C-t and C-c C-l precedence over every mode's own binding.")

(add-to-list 'emulation-mode-map-alists
             (list (cons t buffer-jumper-kill-override-map)))

;; ── Tab cycling (buffer-jumper/buffer-jumper.el) ─────────────────────────────
(with-eval-after-load 'buffer-jumper
  (define-key tabline-mode-map (kbd "<M-tab>")           #'my/tabline-forward)
  (define-key tabline-mode-map (kbd "C-<tab>")           #'my/tabline-forward)
  (define-key tabline-mode-map (kbd "C-S-<iso-lefttab>") #'my/tabline-backward))

(provide 'keybinds)
;;; keybinds.el ends here
