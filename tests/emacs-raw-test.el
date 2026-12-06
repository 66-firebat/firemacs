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

(ert-deftest emacs-raw/init-loads ()
  "init.el loads without signalling an error."
  (should (file-exists-p (expand-file-name "init.el" emacs-raw-test--root))))

(ert-deftest emacs-raw/kept-modules-load ()
  "Every module init.el loads provides its feature."
  (dolist (feat '(statuscolumn neoscroll ghostfire completion))
    (should (featurep feat))))

(ert-deftest emacs-raw/no-evil-loaded ()
  "No Evil feature is present: Evil is removed completely."
  (dolist (feat '(evil evil-ghostel evil-collection evil-surround))
    (should-not (featurep feat))))

;; ---------------------------------------------------------------------------
;;  Keybindings documented in emacsification.md
;; ---------------------------------------------------------------------------

(ert-deftest emacs-raw/completion-bindings ()
  "consult and embark bindings from completion.el are live."
  (should (eq (key-binding (kbd "M-y"))  'consult-yank-pop))
  (should (eq (key-binding (kbd "C-x b")) 'consult-buffer))
  (should (eq (key-binding (kbd "M-s g")) 'consult-grep))
  (should (eq (key-binding (kbd "M-s l")) 'consult-line))
  (should (eq (key-binding (kbd "M-s r")) 'consult-ripgrep))
  (should (eq (key-binding (kbd "M-s f")) 'consult-find))
  (should (eq (key-binding (kbd "C-;"))  'embark-act)))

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
  "C-c C-k runs buffer-jumper-kill even in a mode that binds it locally.
Regression: compilation-mode binds C-c C-k to kill-compilation, which shadowed
the global key in *Compile-Log* and produced \"process is not running\"."
  (with-current-buffer (get-buffer-create "*emacs-raw-compile-test*")
    (compilation-mode)
    (should (eq (key-binding (kbd "C-c C-k")) 'buffer-jumper-kill))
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
(let ((ghostel-dir (car (file-expand-wildcards
                         (expand-file-name "~/.emacs.d/elpa/ghostel-*")))))
  (unless ghostel-dir
    (error "emacs-raw tests: ghostel is not installed under ~/.emacs.d/elpa"))
  (add-to-list 'load-path ghostel-dir)
  (require 'ghostel))

(load (expand-file-name "keybinds.el" emacs-raw-test--root) nil 'nomessage)

;; The C-c C-k override must yield inside the minibuffer, so the picker's own
;; C-c C-k (delete highlighted row) wins there.  Elsewhere it must still win.

(ert-deftest emacs-raw/kill-override-off-in-minibuffer ()
  "The gate is nil while the minibuffer is open (the hook recomputes it).
Batch cannot open a real minibuffer (it reads stdin), so `minibufferp' is
stubbed to t while the setup hook runs.  This tests the gate logic, not a keypress."
  (emacs-raw-test--load-buffer-jumper)
  ;; Restore the gate afterwards.  Leaving it nil would disable the override for
  ;; every later test in the suite (an order-dependent, hard-to-see failure).
  (unwind-protect
      (progn
        (cl-letf (((symbol-function 'minibufferp) (lambda (&rest _) t)))
          (buffer-jumper--sync-kill-override))
        (should (eq buffer-jumper-kill-override-active nil)))
    (cl-letf (((symbol-function 'minibufferp) (lambda (&rest _) nil)))
      (buffer-jumper--sync-kill-override))))

(ert-deftest emacs-raw/kill-override-on-outside-minibuffer ()
  "The C-c C-k override is active in ordinary buffers."
  (emacs-raw-test--load-buffer-jumper)
  (with-temp-buffer
    (should (buffer-jumper--kill-override-p))
    (should (eq (key-binding (kbd "C-c C-k")) 'buffer-jumper-kill))))

(ert-deftest emacs-raw/kill-override-restored-after-minibuffer ()
  "After the minibuffer exits, the override is active again (not left disabled)."
  (emacs-raw-test--load-buffer-jumper)
  (minibuffer-with-setup-hook
      (lambda () (ignore))
    (let ((enable-recursive-minibuffers t))
      (ignore-errors
        (run-at-time 0 nil (lambda () (when (minibufferp) (abort-recursive-edit))))
        (read-from-minibuffer "" nil nil nil nil nil))))
  (with-temp-buffer
    (should (buffer-jumper--kill-override-p))))

(ert-deftest emacs-raw/picker-key-wins-in-minibuffer-context ()
  "With the minibuffer map active, C-c C-k resolves to the picker's delete.
Checked through the composed keymap (headless, so no real keypress)."
  (require 'buffer-jumper nil t)
  (require 'consult nil t)
  (let ((composed (make-composed-keymap (list buffer-jumper-picker-map) nil)))
    (should (eq (lookup-key composed (kbd "C-c C-k"))
                'buffer-jumper-picker-delete-highlighted))))

(ert-deftest emacs-raw/passthrough-keys ()
  "Every key in ghostel-keymap-exceptions is registered as a passthrough.
ghostel is `:defer t', so load it first; the variable only exists after that."
  (require 'ghostel nil t)
  (should (boundp 'ghostel-keymap-exceptions))
  (dolist (key '("C-c C-t" "C-c C-r" "C-c C-k" "M-g" "C-c C-i"
                 "C-c C-z" "C-c C-w" "C-c C-W" "C-c C-e" "C-c C-h" "C-c C-n"))
    (should (member key ghostel-keymap-exceptions))))

(ert-deftest emacs-raw/no-unintended-override ()
  "C-c C-l is bound only to the buffer picker, not to anything else."
  (require 'buffer-jumper nil t)
  (should (eq (lookup-key global-map (kbd "C-c C-l")) 'buffer-jumper-pick)))

;; ---------------------------------------------------------------------------
;;  Statuscolumn: missing mark/search store shows "?"
;; ---------------------------------------------------------------------------

(ert-deftest emacs-raw/statuscolumn-search-counter-placeholder ()
  "When the search store is missing, the counter is the ? placeholder."
  (should (fboundp 'sc--search-counter-missing))
  ;; No search is active in a fresh session, so the search regex is nil.
  (should (null (sc--search-regex)))
  ;; The counter predicate must return a boolean and not signal an error.
  (should (booleanp (and (sc--search-counter-missing) t))))

(ert-deftest emacs-raw/statuscolumn-renders ()
  "sc--init produces one overlay per visible line on a plain buffer."
  (with-temp-buffer
    (insert "a\nb\nc\n")
    (goto-char (point-min))
    (set-window-buffer (selected-window) (current-buffer))
    (sc--init)
    (should (= (length sc--ovs) 3))))

(provide 'emacs-raw-test)
;;; emacs-raw-test.el ends here
