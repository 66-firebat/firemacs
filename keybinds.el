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
(global-set-key (kbd "M-y")   #'consult-yank-pop)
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
  (dolist (key '("C-c C-t" "C-c C-r" "C-c C-k" "M-g" "C-c C-i"
                 "C-c C-z" "C-c C-w" "C-c C-W" "C-c C-e" "C-c C-h" "C-c C-n"))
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

;; Inside the picker's minibuffer: C-c C-k deletes the HIGHLIGHTED row (not the
;; current buffer).  Bound on the picker's own map, which is only live in the picker.
(with-eval-after-load 'buffer-jumper
  (define-key buffer-jumper-picker-map (kbd "C-c C-k")
              #'buffer-jumper-picker-delete-highlighted))

;; C-c C-k and C-c C-t must always do what they say.  Some modes bind them
;; locally (for example compilation-mode -> kill-compilation, and ghostel's own
;; C-c prefix -> ghostel-copy-mode), and a local map shadows the global one.  This emulation map is consulted before every mode's own map,
;; so buffer-jumper-kill wins everywhere.
(defvar buffer-jumper-kill-override-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-k") #'buffer-jumper-kill)
    (define-key map (kbd "C-c C-t") #'my/ghostel-new)
    (define-key map (kbd "C-c C-l") #'buffer-jumper-pick)
    map)
  "Keymap that gives C-c C-k, C-c C-t and C-c C-l precedence over every mode's own binding.")

(defvar buffer-jumper-kill-override-active t
  "When non-nil, `buffer-jumper-kill-override-map' is in effect.")

(add-to-list 'emulation-mode-map-alists
             (list (cons 'buffer-jumper-kill-override-active
                         buffer-jumper-kill-override-map)))

;; ── Tab cycling (buffer-jumper/buffer-jumper.el) ─────────────────────────────
(with-eval-after-load 'buffer-jumper
  (define-key tabline-mode-map (kbd "<M-tab>")           #'my/tabline-forward)
  (define-key tabline-mode-map (kbd "C-<tab>")           #'my/tabline-forward)
  (define-key tabline-mode-map (kbd "C-S-<iso-lefttab>") #'my/tabline-backward))

(provide 'keybinds)
;;; keybinds.el ends here
