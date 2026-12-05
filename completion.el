;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  completion.el — minibuffer completion stack
;;
;;  Kept from the original config (see KEEP.md):
;;    - vertico      vertical completion UI
;;    - marginalia   annotations on completion candidates
;;    - orderless    completion style (space-separated components)
;;    - consult      search and navigation commands
;;    - embark       context actions (C-;)
;;    - embark-consult  embark integration for consult
;;
;;  Used by ghostfire.el's zoxide travel (consult, embark, vertico).
;; =============================================================================

(use-package vertico
  :demand t
  :config
  (vertico-mode 1)
  (setq vertico-cycle t))

(use-package marginalia
  :demand t
  :config
  (marginalia-mode 1))

(use-package orderless
  :custom
  (completion-styles '(orderless basic))
  (completion-category-overrides '((file (styles orderless basic)))))

(use-package consult
  :demand t
  ;; Bindings: keybinds.el
  :config
  (setq consult-narrow-key "<"))

(use-package embark
  :demand t
  ;; Bindings: keybinds.el
  :config
  (setq embark-prompter 'embark-verbose-prompter))

(use-package embark-consult
  :demand t)

(provide 'completion)
;;; completion.el ends here
