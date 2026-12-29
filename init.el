;; -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  emacs-raw — minimal base config
;;
;;  Kept modules (see KEEP.md):
;;    - statuscolumn/         statuscolumn with letter jump labels
;;    - buffer-jumper/        buffer picker + jump labels + kill (tab bar removed)
;;    - ghostel/ghostfire.el  ghostel terminal (not evil-ghostel)
;;    - neoscroll.el          smooth scrolling
;;
;;  Everything else has been removed. No Evil, no modal bindings.
;; =============================================================================

;; ---------------------------------------------------------------------------
;;  1.  Package management
;; ---------------------------------------------------------------------------

(require 'package)

(add-to-list 'package-archives
             '("melpa" . "https://melpa.org/packages/") t)

(package-initialize)

;; use-package is built into Emacs 29+; install it only if missing.
(unless (package-installed-p 'use-package)
  (package-refresh-contents)
  (package-install 'use-package))

(eval-when-compile
  (require 'use-package))

(setq use-package-always-ensure t)

;; Custom writes here instead of the user init file.  Needed because the
;; firemacs launcher starts Emacs with -q, which leaves no init file for
;; Custom to write to.
(setq custom-file (expand-file-name "custom.el" user-emacs-directory))
(load custom-file 'noerror 'nomessage)

;; ---------------------------------------------------------------------------
;;  2.  Plain Emacs defaults
;; ---------------------------------------------------------------------------

(menu-bar-mode -1)
(tool-bar-mode -1)
(scroll-bar-mode -1)
(tooltip-mode -1)

;; No fringe: the narrow strip Emacs draws left/right of the text area (the
;; default `fringe` face is a light blue-grey, which read as an unwanted border
;; around the buffer, especially with no theme loaded).  diff-hl indicators are
;; unaffected: this config uses `diff-hl-margin-mode' (margin, not fringe).
(set-fringe-mode 0)

(setq inhibit-startup-screen t)
(setq initial-scratch-message nil)
(defalias 'yes-or-no-p 'y-or-n-p)
(setq ring-bell-function 'ignore)

;; Backups and auto-saves live out of the way.
(make-directory "~/.emacs.d/backups" t)
(make-directory "~/.emacs.d/auto-save" t)
(setq backup-directory-alist '(("." . "~/.emacs.d/backups")))
(setq auto-save-file-name-transforms '((".*" "~/.emacs.d/auto-save/" t)))

(setq find-file-visit-truename t)
;; Isearch: show "current/total" match numbers in the search prompt, e.g.
;; "I-search: foo [3/47]".  Needs lazy-highlight on too, or nothing is shown.
(setq isearch-lazy-count t
      isearch-lazy-highlight t)
(show-paren-mode 1)
(add-hook 'before-save-hook #'delete-trailing-whitespace)
(global-auto-revert-mode 1)
(save-place-mode 1)
(recentf-mode 1)
(setq recentf-max-saved-items 100)
(add-hook 'find-file-hook #'recentf-track-opened-file)

;; Keep the GC threshold high during startup, then relax it.
(setq gc-cons-threshold 100000000)
(add-hook 'emacs-startup-hook
          (lambda () (setq gc-cons-threshold 800000)))

;; ---------------------------------------------------------------------------
;;  3.  Kept modules
;; ---------------------------------------------------------------------------

(defvar my/init-dir
  (file-name-directory (file-truename (or load-file-name buffer-file-name)))
  "Directory containing this init file.")

(defun my/load-module (name)
  "Load the module NAME relative to this config directory."
  (load (expand-file-name name my/init-dir) nil 'nomessage))

;; GPU cursor shader.  `gpu-cursor-animation' = 'shader' means the effect comes
;; from the GLSL file named by `gpu-cursor-shader'.  The shader only runs for a
;; short time after the cursor moves (see `gpu-cursor-shader-duration'), so it
;; costs nothing while the cursor is idle.
;;
;; NOTE: compiling a shader needs the programs `glslang' and `spirv-cross'.
;; Guard the require: plain GUI/terminal Emacs builds (no `gpu' feature, as with
;; emacs-dmacs not installed) must not hard-fail startup.
(when (require 'gpu nil t)
  (setopt gpu-cursor-shader (expand-file-name "shaders/cursor_blaze.glsl" my/init-dir)
          gpu-cursor-animation 'shader
          ;; Keep running the cursor effect while typing, not only when the
          ;; cursor moves on its own.
          gpu-cursor-effects-while-typing t))

;; theme: sets the default background to #2b2b2b.  Loaded FIRST so every later
;; module inherits it; modules that want a different background set it
;; explicitly (diff-hl, fireline, minibuffer-prompt, vertico-current, ...).
(my/load-module "theme/theme.el")

;; fonts: GUI font configuration — sets the default face to a Nerd Font and
;; registers a Nerd Font fallback fontset for the icon ranges.  Loaded EARLY,
;; before anything that draws Nerd Font glyphs (statuscolumn, diff-hl,
;; fireline).  A no-op in a terminal frame.
(my/load-module "fonts/fonts.el")

;; vai: two-letter home-row jump labels, plus the squared glyphs the
;; statuscolumn draws its labels with (vai-encircle-*).  Loaded first so both
;; statuscolumn and buffer-jumper can use it.
(use-package vai
  :ensure nil
  :load-path (lambda () (expand-file-name "vai" my/init-dir))
  :demand t)

;; statuscolumn: gutter with letter jump labels, drawn as squared glyphs from
;; vai, plus the minor-mode indicator on the current line.  fireline (the bottom
;; bar) owns its own scroll-thumb icon; it no longer borrows from here.
(use-package statuscolumn
  :ensure nil
  :load-path (lambda () (expand-file-name "statuscolumn" my/init-dir))
  :after vai
  :demand t
  :config
  (global-sc-mode 1))
;; bookmarks: maps Emacs bookmarks to statuscolumn lines (the gutter icon).
;; Loaded after statuscolumn so sc--bookmark-glyph can delegate to it.
(use-package bookmarks
  :ensure nil
  :load-path (lambda () (expand-file-name "bookmarks" my/init-dir))
  :demand t)
(my/load-module "neoscroll.el")      ;; smooth animated scrolling
;; subscript-names: unique buffer names as "bash₂" instead of Emacs' "bash<2>".
;; ghostfire (terminal names) requires it, so it is loaded early.
(use-package subscript-names
  :ensure nil
  :load-path (lambda () (expand-file-name "subscript-names" my/init-dir))
  :demand t)
;; buffer-jumper: buffer picker + tab bar.  Options are set explicitly here.
;; :after vai orders the load; buffer-jumper also checks for vai at runtime
;; and warns if it is missing.
(use-package buffer-jumper
  :ensure nil
  :load-path (lambda () (expand-file-name "buffer-jumper" my/init-dir))
  :after vai
  :demand t
  :custom
  (buffer-jumper-picker-initial-rank 2)         ; picker starts on the previous buffer
  (buffer-jumper-exclude-buffers '("*scratch*" "*Messages*"))
  :config
  (buffer-jumper-check-vai))                    ; enable jump labels, or warn
;; smartwindow: window other/close commands (bound in keybinds.el, C-c C-o prefix).
(my/load-module "smartwindow/smartwindow.el")
;; broot: file manager in a ghostel terminal.  No keybinding: run
;; M-x my/broot-default-directory (C-c C-i now belongs to oil-buffer).
(my/load-module "broot/broot.el")
;; oil-buffer: oil.nvim-style writable directory buffer, a git submodule in
;; oil-buffer/ (see .gitmodules).  Edit the listing, then save (C-c C-s,
;; C-c C-c or :w) to confirm and apply the staged plan.  C-c C-i is bound to
;; `oil-buffer-toggle' in keybinds.el (open, or quit when already inside an oil
;; buffer).  Needs Emacs 31.1+; no runtime dependencies.
(use-package oil-buffer
  :ensure nil
  :load-path (lambda () (expand-file-name "oil-buffer" my/init-dir))
  :demand t
  :custom
  ;; Include dotfiles when a listing opens (as grease was configured).
  (oil-buffer-show-hidden t)
  ;; Reuse the existing buffer for a directory instead of piling up
  ;; `*oil-buffer: DIR*<N>*' buffers when revisiting, and kill the clean oil
  ;; buffer you navigate away from, so at most one clean oil buffer exists
  ;; (both are dev-branch features).
  (oil-buffer-reuse-buffers t)
  (oil-buffer-kill-previous-buffer t))
;; diff-hl: uncommitted-change markers in the left margin (Nerd Font glyphs),
;; via diff-hl-margin-mode.  Loaded after statuscolumn (which reserves the
;; same left margin).
(my/load-module "diff-hl.el")
;; fireline: custom bottom bar (thumb, line:col, branch:commit).  Loaded after statuscolumn
;; so the thumb icon exists.  Not yet the active mode line; see PLAN.md Major 4.3.
(my/load-module "fireline/fireline.el")
;; floatframe: show text in a floating child frame at point.  Thin wrapper over
;; posframe so plugins do not depend on it directly.
;; Soft dependency: with no posframe or no display it is a quiet no-op.
;;
;; posframe is VENDORED, not installed from MELPA: MELPA's package tarballs have
;; been returning 404 (as does its archive-contents index), so `:ensure t`
;; fails at startup with
;;   "Failed to install posframe: https://melpa.org/packages/posframe-....tar: Not found".
;; It is a single-file package, so we keep a checkout under site-lisp/ next to
;; this file and load it from there.  `:ensure nil` stops use-package trying to
;; reach MELPA.  See NOTES.md for the MELPA 404 investigation.
(use-package posframe
  :ensure nil
  :load-path (lambda () (expand-file-name "site-lisp/posframe" my/init-dir))
  :demand t)
(use-package floatframe
  :ensure nil
  :load-path (lambda () (expand-file-name "floatframe" my/init-dir))
  :after posframe
  :demand t
  :config
  (floatframe-mode 1))
;; texpreview: render the LaTeX math at point as text with utftex
;; (pkgs/libtexprintf.nix).  No LaTeX run, no images.  Needs AUCTeX's `texmathp'
;; for math detection; degrades to a delimiter scan without it.
(use-package texpreview
  :ensure nil
  :load-path (lambda () (expand-file-name "texpreview" my/init-dir))
  :after floatframe
  :demand t)
;; xenops: automatic LaTeX math/table/TikZ previews as SVG images, in LaTeX
;; buffers (it replaces AUCTeX's preview-latex).  A git submodule in xenops/
;; (see .gitmodules); the Lisp lives in xenops/lisp/.  Needs a real LaTeX run
;; (latex + dvisvgm, both on PATH) and a GUI frame to show the images.  Turned
;; on in every LaTeX buffer by the hook below.  Keys come from xenops' own
;; `xenops-mode-map' (C-c ! render/toggle at point, C-c , prefix for the rest,
;; C-c / xen-mode); nothing is bound in keybinds.el.
;;
;; Dependencies: auctex, avy, dash, f and s are already installed from MELPA.
;; aio is VENDORED under site-lisp/aio (a submodule, like posframe) rather than
;; `:ensure t', because of the MELPA 404 problem described at posframe above.
(use-package aio
  :ensure nil
  :load-path (lambda () (expand-file-name "site-lisp/aio" my/init-dir))
  :defer t)
(use-package xenops
  :ensure nil
  :load-path (lambda () (expand-file-name "xenops/lisp" my/init-dir))
  :commands xenops-mode
  :hook (LaTeX-mode . xenops-mode))
;; DPI fallback for LaTeX previews.  xenops (and org's own LaTeX preview) size
;; images with `org--get-display-dpi', which divides pixels by the monitor's
;; physical size in mm.  This monitor (Kamvas 16 under pgtk) reports 0 mm, so
;; the division overflows and EVERY xenops render fails silently with
;; `overflow-error' (no image, no message).  When the display reports no
;; physical size, use `my/display-dpi-fallback' instead.
(defvar my/display-dpi-fallback 188
  "DPI to assume when the display reports a physical size of 0 mm.
188 is the Kamvas 16 panel (15.6\", 2560x1440).")
(defun my/org-display-dpi-fallback (orig &rest args)
  "Call ORIG with ARGS unless the display has no physical size."
  (if (and (display-graphic-p) (> (display-mm-height) 0))
      (apply orig args)
    my/display-dpi-fallback))
(advice-add 'org--get-display-dpi :around #'my/org-display-dpi-fallback)
;; titlebar: window title "BUFFER : DEFAULT-DIRECTORY" on every frame.  GUI
;; frames get it through `frame-title-format'; terminal frames through OSC 2,
;; since by default Emacs sends no title escape to a TTY and the terminal
;; (Ghostty) would keep its own default title.  Loaded before keybinds.
(use-package titlebar
  :ensure nil
  :load-path (lambda () (expand-file-name "titlebar" my/init-dir))
  :demand t
  :config
  (titlebar-mode 1))
(use-package avy
  :demand t
  :custom
  (avy-timeout-seconds 0.5))

(my/load-module "completion.el")    ;; vertico, marginalia, orderless, consult, embark
(my/load-module "ghostel/ghostfire.el") ;; ghostel terminal

;; All key bindings are applied here, after every module has loaded.
(my/load-module "keybinds.el")

(provide 'init)
;;; init.el ends here
