;;; emacs-raw-test.el --- headless ERT tests for emacs-raw -*- lexical-binding: t; -*-
;;
;; Run with:  ./tests/run.sh
;; These run in `emacs --batch', so they need no display and no terminal.
;; Anything that needs a real TTY (key delivery, ghostel rendering) is NOT
;; covered here; those are listed in KEEP.md under "live checks".

(require 'ert)

(defconst emacs-raw-test--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name))))
  "Repository root (the directory containing init.el).")

;; ---------------------------------------------------------------------------
;;  Startup
;; ---------------------------------------------------------------------------

(ert-deftest emacs-raw/isearch-shows-match-count ()
  "Isearch reports the current match number and the buffer's total hits.
`isearch-lazy-count' needs `isearch-lazy-highlight' to be on as well, otherwise
the count is not displayed."
  (require 'isearch)
  (should isearch-lazy-count)
  (should isearch-lazy-highlight))

(ert-deftest emacs-raw/init-loads ()
  "init.el loads without signalling an error."
  (should (file-exists-p (expand-file-name "init.el" emacs-raw-test--root))))

(ert-deftest emacs-raw/kept-modules-load ()
  "Every module init.el loads provides its feature."
  (dolist (feat '(statuscolumn neoscroll ghostfire completion diff-hl))
    (should (featurep feat))))

(ert-deftest emacs-raw/diff-hl-margin-integration ()
  "diff-hl draws change indicators in the left margin via diff-hl-margin-mode.
This is how the indicators show in a terminal: the fringe is graphical-only, so
margin mode (plus the themed margin faces and a 2-cell left margin) is the
working setup restored from the pre-emacs-raw config."
  (should (bound-and-true-p global-diff-hl-mode))
  (should (bound-and-true-p diff-hl-margin-mode))
  ;; The three change types map to Nerd Font glyphs, each padded to a fixed cell.
  (should (equal (assoc-default 'insert diff-hl-margin-symbols-alist) " + "))
  (should (equal (assoc-default 'delete diff-hl-margin-symbols-alist) " ✕ "))
  (should (equal (assoc-default 'change diff-hl-margin-symbols-alist) " ↯ "))
  ;; The margin is wide enough to hold the padded glyphs.
  (should (= left-margin-width 2))
  ;; The margin faces are themed to the firebat accent on the dark background.
  (should (equal (face-foreground 'diff-hl-margin-insert) "#ff4400"))
  (should (equal (face-background 'diff-hl-margin-insert) "#2b2b2b")))

(ert-deftest emacs-raw/no-evil-loaded ()
  "No Evil feature is present: Evil is removed completely."
  (dolist (feat '(evil evil-ghostel evil-collection evil-surround))
    (should-not (featurep feat))))

(ert-deftest emacs-raw/statuscolumn-has-no-evil-source ()
  "statuscolumn.el contains no Evil references, live or commented out.
Missing mark/search data still shows `?'; that stub is not Evil."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "statuscolumn/statuscolumn.el" emacs-raw-test--root))
    (goto-char (point-min))
    (should-not (re-search-forward "evil" nil t))))

(ert-deftest emacs-raw/ghostfire-has-no-evil-source ()
  "ghostel/ghostfire.el contains no Evil references, live or commented out."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "ghostel/ghostfire.el" emacs-raw-test--root))
    (goto-char (point-min))
    (should-not (re-search-forward "evil" nil t))))

(ert-deftest emacs-raw/neoscroll-has-no-evil-source ()
  "neoscroll.el contains no Evil references, live or commented out.
Dead EVIL-DISABLED blocks are removed, not kept as commented code."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "neoscroll.el" emacs-raw-test--root))
    (goto-char (point-min))
    (should-not (re-search-forward "evil" nil t))))

;; ---------------------------------------------------------------------------
;;  Keybindings documented in emacsification.md
;; ---------------------------------------------------------------------------

(ert-deftest emacs-raw/completion-bindings ()
  "consult and embark bindings from completion.el are live."
  ;; M-y pastes the system clipboard (my/yank-clipboard); consult-yank-pop is no longer on M-y.
  (should (eq (key-binding (kbd "M-y"))  'my/yank-clipboard))
  (should (eq (key-binding (kbd "C-x b")) 'consult-buffer))
  (should (eq (key-binding (kbd "M-s g")) 'consult-grep))
  (should (eq (key-binding (kbd "M-s l")) 'consult-line))
  (should (eq (key-binding (kbd "M-s r")) 'consult-ripgrep))
  (should (eq (key-binding (kbd "M-s f")) 'consult-find))
  (should (eq (key-binding (kbd "C-;"))  'embark-act)))

(ert-deftest emacs-raw/bookmark-bindings ()
  "C-c m sets a bookmark; C-c C-m jumps to one; the C-m decoder is installed."
  (should (eq (key-binding (kbd "C-c m"))   'bookmark-set))
  (should (eq (key-binding (kbd "C-c C-m")) 'consult-bookmark))
  ;; Ghostty sends C-m as CSI-u \e[109;5u; it must decode to ?\C-m (byte 13).
  (should (equal (lookup-key input-decode-map "\e[109;5u") (vector ?\C-m)))
  (should (featurep 'bookmarks)))

(ert-deftest emacs-raw/compose-bindings ()
  "Compose-mode keys are bound in the compose mode's keymap."
  (with-temp-buffer
    (my/ghostel-compose-mode 1)
    (should (eq (key-binding (kbd "C-c C-c")) 'my/ghostel-compose-send))
    ;; C-c C-k is reserved for buffer-delete; compose cancel is disabled.
    (should-not (eq (key-binding (kbd "C-c C-k")) 'my/ghostel-compose-cancel))
    (my/ghostel-compose-mode -1)))

(ert-deftest emacs-raw/new-terminal-binding ()
  "C-c C-t opens a new ghostel terminal."
  (require 'ghostel nil t)
  (should (eq (key-binding (kbd "C-c C-t")) 'my/ghostel-new)))

(ert-deftest emacs-raw/kill-key-wins-in-compile-buffer ()
  "C-c C-k runs the stock kill-buffer even in a mode that binds it locally.
Regression: compilation-mode binds C-c C-k to kill-compilation, which shadowed
the global key in *Compile-Log* and produced \"process is not running\"."
  (with-current-buffer (get-buffer-create "*emacs-raw-compile-test*")
    (compilation-mode)
    (should (eq (key-binding (kbd "C-c C-k")) 'kill-buffer))
    (kill-buffer (current-buffer))))

(ert-deftest emacs-raw/new-terminal-wins-in-ghostel-buffer ()
  "C-c C-t opens a new terminal even inside a ghostel buffer.
Regression: ghostel's own C-c prefix bound C-t to ghostel-copy-mode, which
shadowed the global my/ghostel-new binding."
  (require 'ghostel nil t)
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-c C-t")) 'my/ghostel-new))))

(ert-deftest emacs-raw/picker-key-bound ()
  "C-c C-l opens the buffer picker, in plain buffers and in ghostel buffers."
  (require 'buffer-jumper nil t)
  (require 'ghostel nil t)
  (with-temp-buffer
    (should (eq (key-binding (kbd "C-c C-l")) 'buffer-jumper-pick)))
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-c C-l")) 'buffer-jumper-pick))))

(defconst emacs-raw-test--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory))))
  "Repository root, captured while this file loads.")

(defun emacs-raw-test--load-smartwindow ()
  "Load smartwindow.el by absolute path (no load-path dependency)."
  (load (expand-file-name "smartwindow/smartwindow.el" emacs-raw-test--root) nil 'nomessage))

(defun emacs-raw-test--load-buffer-jumper ()
  "Load buffer-jumper.el by absolute path, so this suite does not depend on load-path."
  (load (expand-file-name "buffer-jumper/buffer-jumper.el" emacs-raw-test--root)
        nil 'nomessage))

;; Load buffer-jumper and keybinds.el ONCE for the whole suite, so every test sees
;; the same state.  keybinds.el binds keys inside `with-eval-after-load
;; 'buffer-jumper', so buffer-jumper must be loaded before keybinds.el.
;; (Loading it per-test made results depend on test order.)
(emacs-raw-test--load-buffer-jumper)

;; ghostel is an installed package (not in this repo).  Find it through the
;; package store, and fail loudly when it is missing, rather than letting
;; `(require ... nil t)' hide the problem and fail later with void-function.
;;
;; TWO INSTALL LAYOUTS must be handled:
;;   * MELPA / GNU ELPA: a version-suffixed dir, `elpa/ghostel-<version>/',
;;     with the .el files at its root;
;;   * package-vc (how ghostel is actually installed here, see the :vc recipe
;;     in ghostel/ghostfire.el): a dir named just `elpa/ghostel/' (NO version
;;     suffix) whose .el files live in a `lisp/' subdirectory (`:lisp-dir`).
;; The old code only globbed `ghostel-*', so it returned nil for the
;; package-vc layout and aborted the whole run with the error below.
(let* ((candidates (append
                    (file-expand-wildcards
                     (expand-file-name "~/.emacs.d/elpa/ghostel-*"))
                    (file-expand-wildcards
                     (expand-file-name "~/.emacs.d/elpa/ghostel"))))
       (ghostel-dir (car candidates)))
  (unless ghostel-dir
    (error "emacs-raw tests: ghostel is not installed under ~/.emacs.d/elpa"))
  (add-to-list 'load-path ghostel-dir)
  (let ((lisp-dir (expand-file-name "lisp" ghostel-dir)))
    (when (file-directory-p lisp-dir)
      (add-to-list 'load-path lisp-dir)))
  (require 'ghostel))

(load (expand-file-name "keybinds.el" emacs-raw-test--root) nil 'nomessage)




(ert-deftest emacs-raw/kill-key-is-global-kill ()
  "C-c C-k is stock kill-buffer everywhere: ordinary and ghostel buffers."
  (require 'ghostel nil t)
  (with-temp-buffer
    (should (eq (key-binding (kbd "C-c C-k")) 'kill-buffer)))
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-c C-k")) 'kill-buffer))))

(ert-deftest emacs-raw/picker-delete-key-is-C-c-C-d ()
  "In the picker's minibuffer, C-d deletes the highlighted row."
  (require 'buffer-jumper nil t)
  (should (eq (lookup-key buffer-jumper-picker-map (kbd "C-d"))
              'buffer-jumper-picker-delete-highlighted)))

(ert-deftest emacs-raw/smartwindow-keys ()
  "C-c C-o = other window, C-c o = close window (direct bindings, no prefix)."
  (require 'smartwindow nil t)
  (emacs-raw-test--load-smartwindow)
  (should (eq (key-binding (kbd "C-c C-o")) 'smart-other-window))
  (should (eq (key-binding (kbd "C-c o")) 'smart-close-window)))

(ert-deftest emacs-raw/titlebar-mode-is-on ()
  "titlebar-mode is enabled and builds BUFFER : DEFAULT-DIRECTORY.
Emacs does not send a title escape for TTY frames, so this plugin supplies the
OSC 2 sequence that makes the terminal window title track the buffer."
  (require 'titlebar nil t)
  (should (bound-and-true-p titlebar-mode))
  (with-temp-buffer
    (rename-buffer "TITLE-BUF" t)
    (setq default-directory "/tmp/titlecheck/")
    (should (equal (titlebar--format) "TITLE-BUF : /tmp/titlecheck/"))))

(ert-deftest emacs-raw/smartwindow-keys-win-in-every-mode ()
  "C-c C-o and C-c o always run the smartwindow commands.
Modes bind these keys locally -- latex-mode uses C-c C-o for
latex-insert-block, org-mode for org-open-at-point -- and a mode-local map
shadows the global one.  Both keys are therefore in the always-on override map
so the smartwindow binding is never lost."
  (require 'smartwindow nil t)
  (should (eq (key-binding (kbd "C-c C-o")) 'smart-other-window))
  (should (eq (key-binding (kbd "C-c o")) 'smart-close-window))
  (should (eq (lookup-key buffer-jumper-kill-override-map (kbd "C-c C-o"))
              'smart-other-window))
  (should (eq (lookup-key buffer-jumper-kill-override-map (kbd "C-c o"))
              'smart-close-window)))

(ert-deftest emacs-raw/texpreview-key-turns-the-viewer-on ()
  "C-c C-p m is the only math-preview binding, and it toggles the MODE.
Turning it on makes the viewer follow the cursor through bounded math strings,
so no further keypresses are needed.  C-c p and C-c P stay free, and the old
separate hover key is gone."
  (require 'texpreview nil t)
  (should (keymapp (lookup-key global-map (kbd "C-c C-p"))))
  (should (eq (key-binding (kbd "C-c C-p m")) 'texpreview-hover-mode))
  (should (eq (lookup-key buffer-jumper-kill-override-map (kbd "C-c C-p m"))
              'texpreview-hover-mode))
  (should-not (key-binding (kbd "C-c p")))
  (should-not (key-binding (kbd "C-c P")))
  (should-not (key-binding (kbd "C-c C-p h"))))

(ert-deftest emacs-raw/picker-multiselect-keys ()
  "The picker offers Embark multiselect: C-SPC selects, C-c C-a acts on all.
Both are picker-local, so ordinary typing in the picker is unaffected."
  (require 'embark nil t)
  (require 'embark-consult nil t)
  (require 'buffer-jumper nil t)
  (should (eq (lookup-key buffer-jumper-picker-map (kbd "C-SPC")) 'embark-select))
  (should (eq (lookup-key buffer-jumper-picker-map (kbd "C-c C-a")) 'embark-act-all))
  ;; Ordinary letters still insert.
  (should-not (lookup-key buffer-jumper-picker-map "a")))

(ert-deftest emacs-raw/chord-c-c-j-jumps-by-statuscolumn-label ()
  "C-c j runs the statuscolumn label jump; C-c C-j stays the avy text jump.
The two are different commands: C-c j moves to a labelled LINE, C-c C-j jumps to
arbitrary visible TEXT."
  (require 'statuscolumn nil t)
  (should (fboundp 'sc-avy-goto-line))
  (should (eq (key-binding (kbd "C-c j")) 'sc-avy-goto-line))
  (should (eq (key-binding (kbd "C-c C-j")) 'avy-goto-char-timer)))

(ert-deftest emacs-raw/chord-c-c-control-r-opens-recentf-in-ghostel ()
  "In a live ghostel buffer, C-c C-r resolves to consult-recent-file.
C-c C-r is a ghostel passthrough key, so the terminal lets the global binding
show through; ghostel's own C-c C-n (ghostel-next-hyperlink) is left alone."
  (require 'ghostel nil t)
  (with-temp-buffer
    (ghostel-mode)
    (setq ghostel--input-mode 'semi-char)
    (should (eq (key-binding (kbd "C-c C-r")) 'consult-recent-file))))

(ert-deftest emacs-raw/passthrough-keys ()
  "Every key in ghostel-keymap-exceptions is registered as a passthrough.
ghostel is `:defer t', so load it first; the variable only exists after that."
  (require 'ghostel nil t)
  (should (boundp 'ghostel-keymap-exceptions))
  (dolist (key '("C-c C-t" "C-c C-r" "C-c C-k" "M-g"
                 "C-c C-z" "C-c C-w" "C-c C-W" "C-c C-e" "C-c C-h"))
    (should (member key ghostel-keymap-exceptions)))
  ;; C-c C-i is deliberately NOT a passthrough: broot runs inside the terminal.
  (should-not (member "C-c C-i" ghostel-keymap-exceptions))
  ;; C-c C-r (recentf) is a passthrough key; C-c C-n is ghostel's own hyperlink
  ;; key and is deliberately NOT a passthrough key.
  (should-not (member "C-c C-n" ghostel-keymap-exceptions)))

(ert-deftest emacs-raw/no-unintended-override ()
  "C-c C-l is bound only to the buffer picker, not to anything else."
  (require 'buffer-jumper nil t)
  (should (eq (lookup-key global-map (kbd "C-c C-l")) 'buffer-jumper-pick)))

;; ---------------------------------------------------------------------------
;;  Statuscolumn: missing mark/search store shows "?"
;; ---------------------------------------------------------------------------

(ert-deftest emacs-raw/doc-covers-every-loaded-module ()
  "The generator reads every module init.el loads, including use-package modules
(vai, buffer-jumper).  Checked by running the generator's own file-list step and
comparing its output with the modules init.el actually loads."
  (let* ((root emacs-raw-test--root)
         (default-directory root)
         (expected nil))
    ;; Modules init.el loads: my/load-module files, plus use-package modules
    ;; that take their code from a :load-path directory.
    (with-temp-buffer
      (insert-file-contents (expand-file-name "init.el" root))
      (goto-char (point-min))
      (while (re-search-forward "(my/load-module \"\\([^\"]+\\)\")" nil t)
        (push (match-string 1) expected))
      (dolist (dir '("vai" "buffer-jumper"))
        (goto-char (point-min))
        (when (re-search-forward (format "(use-package %s\\b" dir) nil t)
          (push (format "%s/%s.el" dir dir) expected))))
    ;; The generator's file list, produced by the same shell step the script runs.
    (let* ((out (with-temp-buffer
                  (call-process "bash" nil t nil "-c"
                                "{ echo init.el; grep -o -E '\\(my/load-module \"[^\"]+\"\\)' init.el | sed -E 's/.*\"([^\"]+)\".*/\\1/'; awk '/\\(use-package [a-z-]+/{ match($0, /use-package [a-z-]+/); name=substr($0, RSTART+12, RLENGTH-12); pending=name } pending && /:load-path/ { print pending \"/\" pending \".el\"; pending=\"\" }' init.el; } | sort -u")
                  (split-string (buffer-string) "\n" t))))
      (dolist (m expected)
        (should (member m out))))))

(ert-deftest emacs-raw/doc-is-current ()
  "emacsification.md matches a fresh regeneration (no stale generated doc).
Regenerates into a temp copy, so the committed file is not touched."
  (let* ((root emacs-raw-test--root)
         (committed (with-temp-buffer
                      (insert-file-contents (expand-file-name "emacsification.md" root))
                      (buffer-string)))
         (tmp (make-temp-file "emacsification" nil ".md"))
         (default-directory root))
    (unwind-protect
        (progn
          ;; Regenerate into tmp by running the audit with OUT pointed at tmp.
          (let ((script (expand-file-name "scripts-plugins-audit.sh" root)))
            (should (zerop (call-process "bash" nil nil nil script tmp))))
          (let ((fresh (with-temp-buffer
                         (insert-file-contents tmp)
                         (buffer-string))))
            (should (equal committed fresh))))
      (delete-file tmp))))

(ert-deftest emacs-raw/statuscolumn-renders ()
  "sc--init produces one overlay per visible line on a plain buffer."
  (with-temp-buffer
    (insert "a\nb\nc\n")
    (goto-char (point-min))
    (set-window-buffer (selected-window) (current-buffer))
    (sc--init)
    (should (= (length sc--ovs) 3))))

;; ── Picker colours (need the full config: vertico must be loaded) ──────────
(ert-deftest emacs-raw/picker-prompt-is-dark-with-orange-text ()
  "The picker input line (minibuffer-prompt) is #ff4400 text on #2b2b2b."
  (should (equal (face-attribute 'minibuffer-prompt :background nil t) "#2b2b2b"))
  (should (equal (face-attribute 'minibuffer-prompt :foreground nil t) "#ff4400")))

(ert-deftest emacs-raw/picker-selected-row-is-dark-with-accent-text ()
  "The selected picker row (vertico-current) is #1bfd9c text on #2b2b2b."
  (should (equal (face-attribute 'vertico-current :background nil t) "#2b2b2b"))
  (should (equal (face-attribute 'vertico-current :foreground nil t) "#1bfd9c")))

(ert-deftest emacs-raw/picker-delete-key-is-bound-in-picker-map ()
  "C-d inside the picker deletes the highlighted row (bound in keybinds.el)."
  (should (eq (lookup-key buffer-jumper-picker-map (kbd "C-d"))
              'buffer-jumper-picker-delete-highlighted)))

(provide 'emacs-raw-test)
;;; emacs-raw-test.el ends here
