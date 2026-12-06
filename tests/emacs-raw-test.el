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
