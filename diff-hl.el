;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  diff-hl.el — Highlight uncommitted changes in the left margin
;;
;;  Uses diff-hl's built-in `diff-hl-margin-mode' (not the fringe), so the
;;  indicators show in a terminal with no graphical fringe.  The glyphs are
;;  Nerd Font symbols drawn in the left margin — the SAME 2-cell margin the
;;  statuscolumn reserves — so they sit just left of the jump-label gutter.
;;
;;  This module holds configuration only; key bindings stay in keybinds.el.
;; =============================================================================

(use-package diff-hl
  :ensure t
  :config
  ;; Left-margin display with Nerd Font icons.  Each glyph is a single cell
  ;; padded with leading/trailing spaces so the margin stays a fixed width.
  (setq diff-hl-margin-symbols-alist
        '((insert   . " + ")
          (delete   . " ✕ ")
          (change   . " ↯ ")
          (unknown  . " ? ")
          (ignored  . " - ")
          (reference . " ↯ ")))

  ;; Enable diff-hl in every file-visiting buffer.
  (global-diff-hl-mode 1)

  ;; Widen the left margin to hold the padded glyphs.  This must be set before
  ;; diff-hl-margin-mode so the margin is wide enough, and it matches the
  ;; width the statuscolumn reserves for its own gutter.
  (setq-default left-margin-width 2)
  (setq left-margin-width 2)

  ;; Draw the indicators in the margin (works in a terminal; the fringe does
  ;; not).  Must come after global-diff-hl-mode so its hooks exist.
  (diff-hl-margin-mode 1)

  ;; Theme the margin glyphs to the firebat palette: accent orange on the
  ;; dark #2b2b2b background (was in the old theme.el).  `ignored' is muted.
  (dolist (face '(diff-hl-margin-insert diff-hl-margin-delete diff-hl-margin-change
                  diff-hl-margin-unknown))
    (set-face-attribute face nil :foreground "#ff4400" :background "#2b2b2b"))
  (set-face-attribute 'diff-hl-margin-ignored nil :foreground "#808080" :background "#2b2b2b")

  ;; Apply the wider margin to every existing window.
  (dolist (win (window-list))
    (set-window-margins win 2 (cdr (window-margins win))))

  ;; Refresh indicators as you type, not only on save.
  (diff-hl-flydiff-mode 1))

(provide 'diff-hl)
;;; diff-hl.el ends here
