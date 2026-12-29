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

;; server must be loaded before keybinds.el so its `server-after-make-frame-hook'
;; exists and keybinds.el's with-eval-after-load 'server takes effect here.
(require 'server)

;; keybinds.el holds the C-c C-i binding and the passthrough list.  Load it here so
;; key tests check the real bindings in every run order, not only after another test
;; happened to load it.  It needs ghostel's exception list, so it loads after ghostel.
(load (expand-file-name "../keybinds.el" broot-test--root) nil 'nomessage)

;; The clipboard reader (my/clipboard-text) and my/yank-clipboard live in ghostfire.el.  Load
;; just those definitions; loading the whole file reorders the terminal keymap (see avy tests).
(defun broot-test--load-defun (name file)
  "Evaluate only the defun NAME from FILE (relative to the repo root)."
  (with-temp-buffer
    (insert-file-contents (expand-file-name file broot-test--root))
    (goto-char (point-min))
    (when (re-search-forward (format "^(defun %s " (regexp-quote name)) nil t)
      (goto-char (match-beginning 0))
      (eval (read (current-buffer)) t))))
(broot-test--load-defun "my/clipboard-text" "../ghostel/ghostfire.el")
(broot-test--load-defun "my/yank-clipboard" "../ghostel/ghostfire.el")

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

;; ── Key C-c C-i (oil-buffer, not broot) ────────────────────────

(ert-deftest keymap/c-c-c-i-resolves-to-oil-buffer ()
  "C-c C-i toggles the oil buffer from an ordinary buffer."
  (with-temp-buffer
    (should (eq (key-binding (kbd "C-c C-i")) 'oil-buffer-toggle))))

(ert-deftest keymap/c-c-c-i-resolves-inside-terminal ()
  "C-c C-i works inside a ghostel terminal (not sent to the shell)."
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-c C-i")) 'oil-buffer-toggle))))

(ert-deftest keymap/c-c-c-i-is-not-a-passthrough ()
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

;; ── C-i reaches the terminal as TAB (not CSI-u) ─────────────────────────────
;; Typing C-i in a ghostel terminal showed "5;5u" (CSI-u), so the shell never got a
;; plain TAB.  Emacs reports C-i as TAB (byte 9) OR as control+i; ghostel's C0
;; workaround only caught the TAB form, so control+i went to the CSI-u encoder.
;; These tests pin the intended behaviour: C-i must send a plain TAB, and C-c C-i
;; must still open broot (the chord is unaffected).

(ert-deftest broot/ctrl-i-sends-plain-tab ()
  "The control+i event inside a ghostel buffer is bound to a plain-TAB sender,
so the terminal receives TAB and not the CSI-u sequence (\e[105;5u)."
  (require 'ghostel nil t)
  (with-temp-buffer
    (ghostel-mode)
    (let ((binding (key-binding (vector (+ ?i (ash 1 26))))))
      (should binding)
      (should (eq binding 'my/ghostel-send-tab)))))

(ert-deftest broot/ctrl-i-and-tab-send-same-bytes ()
  "C-i and TAB resolve to the same plain-TAB behaviour inside ghostel."
  (require 'ghostel nil t)
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-i")) (key-binding (kbd "TAB"))))))

(ert-deftest broot/ctrl-i-survives-ghostel-rebuild ()
  "control+i must still send a plain TAB after ghostel rebuilds its semi-char map.
The binding is re-applied by advice on ghostel--rebuild-semi-char-keymap.  If a ghostel
update renames or drops that function, this test fails loudly instead of the key
silently reverting to CSI-u."
  (require 'ghostel nil t)
  (should (fboundp 'ghostel--rebuild-semi-char-keymap))
  (should (advice-member-p 'my/ghostel--bind-ctrl-i-tab 'ghostel--rebuild-semi-char-keymap))
  (ghostel--rebuild-semi-char-keymap)
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (vector (+ ?i (ash 1 26)))) 'my/ghostel-send-tab))))

(ert-deftest broot/ctrl-i-csi-u-decodes-to-control-i ()
  "Ghostty sends C-i as the CSI-u sequence \\e[105;5u.  Emacs must decode it into the
TAB byte (9), the same event (kbd \"C-c C-i\") produces — not the synthetic control+i
modifier event.  Consistent with the C-j decoder (\\e[106;5u -> ?\\C-j).  Without any
decoder the sequence leaks into the buffer as the text \"5;5u\"."
  (should (equal (lookup-key input-decode-map "\e[105;5u") (vector ?\C-i))))

(ert-deftest broot/ctrl-i-csi-u-decoder-is-terminal-aware ()
  "The CSI-u decoder is installed on every new client frame via
server-after-make-frame-hook, so an emacsclient -nw terminal (a fresh
terminal-local input-decode-map) still decodes C-i.  Without this, the sequence
leaks as \"5;5u\" in every buffer on a TTY client."
  (require 'server)
  (should (memq 'my/install-csi-u-decoders server-after-make-frame-hook)))

(ert-deftest broot/chord-c-c-control-i-opens-broot ()
  "C-c followed by the decoded C-i (TAB byte 9) must open broot.  The decoder turns
ghostty's CSI-u C-i into ?\\C-i, which is exactly the second key of (kbd \"C-c C-i\"),
so a single binding suffices."
  (require 'ghostel nil t)
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (vector 3 ?\C-i)) 'my/broot-default-directory))
    (should (eq (key-binding (vector 3 9)) 'my/broot-default-directory))))

(ert-deftest keys/c-c-c-n-opens-recentf ()
  "C-c C-n must run consult-recent-file in a plain buffer (no terminal passthrough for it)."
  (with-temp-buffer
    (should (eq (key-binding (kbd "C-c C-n")) 'consult-recent-file))))

(ert-deftest keys/clipboard-read-uses-wl-paste ()
  "The clipboard read must come from wl-paste, not gui-selection-value.  In a terminal
(-nw) Emacs under Wayland, gui-selection-value returns nil even though wl-paste returns the
clipboard, so M-y reported an empty clipboard."
  (skip-unless (executable-find "wl-paste"))
  (let ((expected (with-temp-buffer
                    (when (zerop (call-process "wl-paste" nil t nil "--no-newline"))
                      (buffer-string)))))
    (skip-unless (and expected (not (string-empty-p expected))))
    (should (equal (my/clipboard-text) expected))))

(ert-deftest keys/m-y-yanks-global-clipboard ()
  "M-y must insert the system clipboard, not open the kill-ring picker.  The clipboard
source is wl-clipboard (gui-selection-value -> wl-paste on Wayland)."
  (should (eq (key-binding (kbd "M-y")) 'my/yank-clipboard))
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "M-y")) 'my/yank-clipboard))))

(ert-deftest keymap/chord-resolves-after-ctrl-i-fix ()
  "The C-c C-i chord still resolves to the oil-buffer toggle in a terminal after the C-i fix."
  (require 'ghostel nil t)
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-c C-i")) 'oil-buffer-toggle))))

(provide 'broot-test)
;;; broot-test.el ends here
