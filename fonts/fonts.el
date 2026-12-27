;;; fonts.el — Emacs font configuration  -*- lexical-binding: t; -*-
;;
;; Loaded from init.el via (my/load-module "fonts/fonts.el")
;;
;; WHY THIS FILE EXISTS
;; --------------------
;; The Nerd Fonts are installed system-wide (modules/system.nix declares them
;; with `fonts.packages`, and fontconfig resolves them: `fc-match
;; "JetBrainsMono Nerd Font"` works).  Ghostty uses them and renders icons
;; fine.
;;
;; Emacs, however, has NO font configuration of its own, so it falls back to
;; the generic `Monospace` fontconfig alias for `fixed-pitch' (and `default').
;; That alias resolves to an ordinary font with NO Nerd Font glyphs, so every
;; icon codepoint (U+E000–U+F8FF and friends) finds no glyph and shows as blank
;; / tofu in a GUI frame.
;;
;; This was latent while Emacs ran in a terminal (the terminal's own font draws
;; the glyphs); it only surfaced once Emacs ran as a GUI app.
;;
;; NOTE on the "-Mono" suffix: the "Nerd Font Mono" variants are the
;; single-width ones; the plain "Nerd Font" variants have double-width icons
;; which can break column alignment in a monospaced buffer.  The primary
;; family chosen here is the PLAIN "JetBrainsMono Nerd Font" (same as the
;; Ghostty config, which uses `font-family = "JetBrainsMono Nerd Font"`);
;; the fallbacks keep their "-Mono" variants.
;;
;; Other Nerd Font families installed here (modules/system.nix):
;;   JetBrainsMono Nerd Font, SpaceMono Nerd Font Mono,
;;   Overpass Nerd Font Mono, WumpusMono Nerd Font Mono

;;; Code:

(require 'seq)                          ; seq-find

(defun my/fonts-available-p (family)
  "Return non-nil when FAMILY is a font family Emacs can use.
Only meaningful with a real display; in batch `font-family-list' is empty."
  (and (display-graphic-p)
       (member family (font-family-list))))

(defun my/setup-fonts ()
  "Apply the GUI font configuration.

Skipped entirely in a terminal frame: a TTY cannot choose fonts — the terminal
emulator's own font draws every glyph, which is how the icons rendered before
Emacs went graphical."
  (when (display-graphic-p)
    ;; Preferred families in order.  The first one Emacs can actually see wins,
    ;; so this keeps working if a font is uninstalled later.
    (let* ((candidates
            '("JetBrainsMono Nerd Font"         ; matches the Ghostty font
              "SpaceMono Nerd Font Mono"
              "Overpass Nerd Font Mono"
              "WumpusMono Nerd Font Mono"))
           (family (seq-find #'my/fonts-available-p candidates)))
      (if family
          (set-face-attribute 'default nil
                              :family family
                              ;; 140 = 14pt (Emacs expects 1/10 pt units).
                              ;; The `mode-line' faces leave :family/:height
                              ;; unspecified, so they inherit from `default'
                              ;; and the bottom bar scales with the text.
                              :height 140)
        (display-warning
         'fonts
         (format "No Nerd Font found among: %s.  Icons may render as tofu.
Check `fc-list | grep -i nerd' — the fonts come from modules/system.nix
(fonts.packages), so a `nixos-rebuild switch' may be needed."
                 (mapconcat #'identity candidates ", "))
         :warning))

      ;; Fallback fontset for the icon ranges.  Even with the default face set
      ;; to a Nerd Font, not every codepoint is guaranteed to be covered by the
      ;; chosen family (e.g. after switching the default face to a non-patched
      ;; font later).  Registering a Nerd Font for the private-use area keeps
      ;; icons working regardless.
      (dolist (range '((#xe000 . #xf8ff)      ; Nerd Fonts private use area
                       (#xf0000 . #xffffd)))  ; supplementary PUA-A
        (when (my/fonts-available-p "Symbols Nerd Font Mono")
          (set-fontset-font t range
                            (font-spec :family "Symbols Nerd Font Mono")
                            nil 'prepend))))))

(my/setup-fonts)

(provide 'fonts)
;;; fonts.el ends here
