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

;; Bindings are added as the plugins they belong to are rebuilt.
;; (Buffer-jumper: C-c C-l picker, C-c C-k delete — added in the next step.)

(provide 'keybinds)
;;; keybinds.el ends here
