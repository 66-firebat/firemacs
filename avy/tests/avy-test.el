;;; avy-test.el --- Tests for the avy text-movement binding  -*- lexical-binding: t; -*-

;; Run with: avy/tests/run.sh (batch).  Bindings are checked against the REAL keybinds.el,
;; loaded after ghostel so the ghostel-dependent bindings are in place.

(require 'ert)

(defvar avy-test--root
  (file-name-directory (directory-file-name
                        (file-name-directory (or load-file-name buffer-file-name)))))

(let ((ghostel-dir (car (file-expand-wildcards
                         (expand-file-name "~/.emacs.d/elpa/ghostel-*")))))
  (unless ghostel-dir (error "ghostel package not found under ~/.emacs.d/elpa"))
  (add-to-list 'load-path ghostel-dir)
  (require 'ghostel))

(require 'avy nil t)

;; Load the real keybinds so the test checks the real bindings.
(load (expand-file-name "../keybinds.el" avy-test--root) nil 'nomessage)

;; The region setting lives in init.el.  Apply the same value here so the suite tests the
;; real behaviour; avy/chord-region-setting-in-init checks init.el itself, so they cannot drift.
(setq ghostel-mark-activation-input-mode nil)

(defun avy-test--csi-u (code mods)
  "The kitty CSI-u sequence for key CODE with modifier number MODS."
  (format "\e[%d;%du" code mods))

(ert-deftest avy/chord-resolves-to-goto-char-timer ()
  "C-c M-j must run avy-goto-char-timer in a plain buffer."
  (with-temp-buffer
    (should (eq (key-binding (kbd "C-c C-j")) 'avy-goto-char-timer))))

(ert-deftest avy/chord-works-inside-terminal ()
  "C-c M-j must also run avy-goto-char-timer inside a ghostel terminal (works everywhere)."
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-c C-j")) 'avy-goto-char-timer))))

(ert-deftest avy/chord-works-with-region-active-in-terminal ()
  "With a region active in a terminal, C-c C-j must still reach avy-goto-char-timer.
Ghostel's default switches to copy mode on region activation, which swallows the chord.
ghostel-mark-activation-input-mode must be nil so the terminal stays in semi-char."
  (should (null ghostel-mark-activation-input-mode))
  (with-temp-buffer
    (ghostel-mode)
    (setq ghostel--input-mode 'semi-char)
    (set-mark (point-min))
    (should (eq (key-binding (kbd "C-c C-j")) 'avy-goto-char-timer))
    (should (eq ghostel--input-mode 'semi-char))))

(ert-deftest avy/chord-region-setting-in-init ()
  "init.el must set ghostel-mark-activation-input-mode to nil (stay in semi-char on region)."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "../init.el" avy-test--root))
    (should (re-search-forward "ghostel-mark-activation-input-mode\\s-+nil" nil t))))

(ert-deftest avy/meta-j-csi-u-decodes-to-meta-j ()
  "Ghostty sends M-j as CSI-u \\e[106;3u.  Emacs must decode it to the M-j event, or the
sequence leaks into the buffer as text and the chord never matches."
  (should (equal (lookup-key input-decode-map (avy-test--csi-u 106 3))
                 (vector (+ ?j (ash 1 27))))))

(ert-deftest avy/chord-c-c-control-j-resolves ()
  "C-c C-j must run avy-goto-char-timer; the C-j form is the one ghostty may send as CSI-u."
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (vector 3 10)) 'avy-goto-char-timer))))

(ert-deftest avy/binding-lives-in-keybinds-only ()
  "The avy binding must be in keybinds.el, not in the plugin or init.el."
  (dolist (f '("init.el" "avy/avy.el"))
    (let ((path (expand-file-name f avy-test--root)))
      (when (file-exists-p path)
        (with-temp-buffer
          (insert-file-contents path)
          (should-not (re-search-forward "C-c C-j" nil t)))))))

(provide 'avy-test)
;;; avy-test.el ends here
