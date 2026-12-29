;;; theme.el — minimal dark background for the GUI  -*- lexical-binding: t; -*-
;;
;; Loaded from init.el via (my/load-module "theme/theme.el")
;;
;; WHY THIS FILE EXISTS
;; --------------------
;; No theme is loaded, so Emacs' built-in defaults are used: `default' has an
;; UNSPECIFIED background (renders WHITE in a GUI frame), and a few faces are
;; explicitly light (`cursor' is white, `fringe' grey).  The result is a white
;; window with black text.
;;
;; DESIGN — deliberately minimal
;; -----------------------------
;; The only thing this file does is set the BACKGROUND to #2b2b2b (the same
;; dark used by the nvim config and the rest of this setup).  Everything else
;; is left alone:
;;
;;   * 382 of 469 faces in a stock Emacs have `:background unspecified', which
;;     means they INHERIT from `default' at redraw time.  Setting `default'
;;     therefore darkens nearly everything in one assignment.
;;   * Faces that DO have an explicit background keep it — that is the rule:
;;     "the default background is #2b2b2b; set something else explicitly if you
;;     want a different colour".  Modules here already do exactly that
;;     (diff-hl, fireline, minibuffer-prompt, vertico-current, statuscolumn).
;;
;; Not a `deftheme': a full custom theme would have to enumerate every face
;; (the old fire_profile theme.el had 145, most of them for packages that are
;; no longer installed — centaur-tabs, corfu, doom-modeline).  Overriding just
;; the background avoids that maintenance burden and does not fight with the
;; per-module faces above.

;;; Code:

(defconst my/theme-bg "#2b2b2b" "Default background colour (dark).")
(defconst my/theme-fg "#c0c0c1" "Default foreground colour (light).")

(defun my/setup-theme ()
  "Set the default background/foreground for graphical frames.

Only `default' (and the few faces that hard-code a light background) are
touched; the rest inherit from `default'."
  (set-face-attribute 'default nil
                      :background my/theme-bg
                      :foreground my/theme-fg)

  ;; `cursor' has an explicit WHITE background (not inherited from `default'),
  ;; so on the dark background the cursor would be a white block.  Use the
  ;; accent instead.
  (set-face-attribute 'cursor nil :background "#ff4400")

  ;; `fringe' has an explicit GREY background.  The fringe is hidden by
  ;; `(set-fringe-mode 0)' in init.el, but setting it here anyway keeps things
  ;; consistent if the fringe is ever re-enabled.
  (set-face-attribute 'fringe nil :background my/theme-bg :foreground "#8c8c8c")

  ;; Window divider: the line between side-by-side windows.  Without
  ;; `window-divider-mode' Emacs draws it with the FOREGROUND of
  ;; `vertical-border'; with the mode on it uses the three `window-divider*'
  ;; faces.  All are set to the background colour, so the divider blends in.
  (set-face-attribute 'vertical-border nil :foreground my/theme-bg)
  (dolist (face '(window-divider window-divider-first-pixel
                  window-divider-last-pixel))
    (set-face-attribute face nil :foreground my/theme-bg))

  ;; emacs-dmacs draws a GPU border around the SELECTED window (2px by default,
  ;; light blue) — that is the "border around the active panel" that does not
  ;; extend over the echo area.  Disable it: it is a `gpu' backend feature, not
  ;; an Emacs face, so it needs its own variable.
  ;;
  ;;   gpu-window-border-width  — pixels around the selected window, nil = none
  ;;   gpu-window-border-color  — colour name or a face whose foreground is used
  ;;
  ;; `require' is guarded: plain Emacs (no gpu feature / terminal build) must
  ;; not error here.
  (when (require 'gpu nil t)
    (setopt gpu-window-border-width nil)))

(my/setup-theme)

(provide 'theme)
;;; theme.el ends here
