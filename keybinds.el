;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  keybinds.el — every key binding in the config lives in this file.
;;
;;  Rule: plugin files define functions; they do NOT bind keys.  Bindings are
;;  made here.  tests/keybinds-location-test.el fails if a binding appears in
;;  any other file that is not on its allowlist.
;;
;;  Existing scattered bindings (to be moved here) are listed in
;;  tests/keybinds-location-test.el under `keybinds-location/legacy-allowlist'.
;; =============================================================================

;; ── buffer-jumper: tab cycling ──────────────────────────────
;; Functions: buffer-jumper/buffer-jumper.el (my/tabline-forward/backward).
(with-eval-after-load 'buffer-jumper
  (define-key tabline-mode-map (kbd "<M-tab>")         #'my/tabline-forward)
  (define-key tabline-mode-map (kbd "C-<tab>")         #'my/tabline-forward)
  (define-key tabline-mode-map (kbd "C-S-<iso-lefttab>") #'my/tabline-backward))

(provide 'keybinds)
;;; keybinds.el ends here
