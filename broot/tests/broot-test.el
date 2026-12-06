;;; broot-test.el --- behaviour of broot/broot.el -*- lexical-binding: t; -*-
;;
;; Run via broot/tests/run.sh.  Loads broot.el by its real path.  Needs ghostel
;; (installed under ~/.emacs.d/elpa) and the broot binary for the spawn tests.

(require 'ert)

(defconst broot-test--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory))))
  "The broot/ directory.")

;; ghostel is an installed package: locate it and fail loudly if absent.
(let ((ghostel-dir (car (file-expand-wildcards
                         (expand-file-name "~/.emacs.d/elpa/ghostel-*")))))
  (unless ghostel-dir
    (error "broot tests: ghostel is not installed under ~/.emacs.d/elpa"))
  (add-to-list 'load-path ghostel-dir)
  (require 'ghostel))

(load (expand-file-name "broot.el" broot-test--root) nil 'nomessage)

;; ── Major mode ─────────────────────────────────────────────────

(ert-deftest broot/mode-derives-from-ghostel ()
  "broot-mode is a ghostel terminal, so it gets ghostel's machinery."
  (should (fboundp 'broot-mode))
  (should (get 'broot-mode 'derived-mode-parent))
  (with-temp-buffer
    (broot-mode)
    (should (derived-mode-p 'ghostel-mode))
    (should (derived-mode-p 'broot-mode))))

(ert-deftest broot/plain-terminal-is-not-broot ()
  "A plain ghostel buffer is not a broot session."
  (with-temp-buffer
    (ghostel-mode)
    (should-not (derived-mode-p 'broot-mode))))

;; ── Key C-c C-i ────────────────────────────────────────────────

(ert-deftest broot/key-resolves-in-ordinary-buffer ()
  "C-c C-i toggles broot from an ordinary buffer."
  (with-temp-buffer
    (should (eq (key-binding (kbd "C-c C-i")) 'my/broot-default-directory))))

(ert-deftest broot/key-resolves-inside-terminal ()
  "C-c C-i works inside a ghostel terminal (not sent to the shell)."
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-c C-i")) 'my/broot-default-directory))))

(ert-deftest broot/key-is-not-a-passthrough ()
  "C-c C-i must not be in the ghostel passthrough list, so the terminal can run it.
Checked against the REAL list: keybinds.el fills it, so load that first.  Without
this the check passes only because the list is empty, which proves nothing."
  (let ((keybinds (expand-file-name "../keybinds.el" broot-test--root)))
    (load keybinds nil 'nomessage))
  (should (boundp 'ghostel-keymap-exceptions))
  (should-not (member "C-c C-i" ghostel-keymap-exceptions)))

;; ── Toggle ─────────────────────────────────────────────────────

(ert-deftest broot/toggle-opens-when-outside-broot ()
  "Outside a broot session the toggle opens one (calls the opener)."
  (let (opened)
    (cl-letf (((symbol-function 'my/broot--open)
               (lambda (dir) (setq opened dir) (current-buffer))))
      (with-temp-buffer
        (setq default-directory "/tmp/")
        (my/broot-default-directory)))
    (should (equal opened "/tmp/"))))

(ert-deftest broot/toggle-closes-inside-broot ()
  "Inside a broot session the toggle closes it (calls the close handler)."
  (let (closed)
    (cl-letf (((symbol-function 'my/broot--cd-source-on-close)
               (lambda (buf) (setq closed buf))))
      (with-temp-buffer
        (broot-mode)
        (my/broot-default-directory)
        (should (eq closed (current-buffer)))))))

;; ── Live directory ─────────────────────────────────────────────

(ert-deftest broot/current-directory-nil-outside-broot ()
  "Outside a broot session the directory query returns nil, silently."
  (with-temp-buffer
    (should-not (my/broot-current-directory))))

(ert-deftest broot/current-directory-read-from-proc ()
  "The live directory comes from /proc/<pid>/cwd of the broot process."
  (with-temp-buffer
    (broot-mode)
    (setq-local ghostel--pid (emacs-pid))
    ;; The Emacs process's own cwd is a real, readable /proc link.
    (let ((dir (my/broot-current-directory)))
      (should (stringp dir))
      (should (file-directory-p dir))
      (should (string-suffix-p "/" dir)))))

;; ── cd on close ────────────────────────────────────────────────

(ert-deftest broot/close-cds-live-source-terminal ()
  "Closing broot cds the remembered source terminal to broot's directory."
  (let ((sent nil) (switched nil))
    (cl-letf (((symbol-function 'my/broot-sync-default-directory)
               (lambda (&rest _) "/var/tmp/"))
              ((symbol-function 'ghostel-send-string)
               (lambda (s) (setq sent s)))
              ((symbol-function 'switch-to-buffer)
               (lambda (b) (setq switched b))))
      (let ((src (generate-new-buffer "broot-src"))
            (broot (generate-new-buffer "broot")))
        (unwind-protect
            (progn
              (with-current-buffer src (ghostel-mode))
              (with-current-buffer broot
                (broot-mode)
                (setq-local my/broot-source-buffer src))
              ;; The source has a live process only in real use; stub the check.
              (cl-letf (((symbol-function 'process-live-p) (lambda (_) t)))
                (with-current-buffer src
                  (setq-local ghostel--process (start-process "x" nil "true"))))
              (my/broot--cd-source-on-close broot)
              (should (string-match-p "cd /var/tmp" sent))
              (should (eq switched src)))
          (when (buffer-live-p src) (kill-buffer src))
          (when (buffer-live-p broot) (kill-buffer broot)))))))

;; ── ghostfire handlers that depend on broot (Major 2, step 2.4) ──────────────
;; The M-t dispatcher in ghostel/ghostfire.el calls these from a broot session.
;; ghostfire.el is loaded here so the handlers under test are the real ones.

(defvar broot-test--ghostfire
  (expand-file-name "../ghostel/ghostfire.el" broot-test--root))

(ert-deftest broot/cd-from-broot-spawns-terminal-when-none ()
  "M-t from a broot session with no plain terminal spawns one at broot's directory
and kills the broot session (no error)."
  (load broot-test--ghostfire nil 'nomessage)
  (let ((spawned nil) (broot (generate-new-buffer "broot-t")))
    (unwind-protect
        (cl-letf (((symbol-function 'my/ghostel--mru-terminal-buffer) (lambda () nil))
                  ((symbol-function 'my/ghostel-new) (lambda (d) (setq spawned d)))
                  ((symbol-function 'my/broot-sync-default-directory)
                   (lambda (&rest _) "/var/tmp/"))
                  ((symbol-function 'switch-to-buffer) (lambda (&rest _) nil)))
          (with-current-buffer broot
            (broot-mode)
            (my/ghostel-cd-from-broot))
          (should (equal spawned "/var/tmp/"))
          (should-not (buffer-live-p broot)))
      (when (buffer-live-p broot) (kill-buffer broot)))))

(ert-deftest broot/sync-reads-live-directory ()
  "The M-t handler's directory source, my/broot-sync-default-directory, reads the
live /proc directory of a broot session and sets default-directory from it."
  (with-temp-buffer
    (broot-mode)
    (setq-local ghostel--pid (emacs-pid))
    (let ((dir (my/broot-sync-default-directory)))
      (should (stringp dir))
      (should (file-directory-p dir))
      (should (equal default-directory dir)))))

(provide 'broot-test)
;;; broot-test.el ends here
