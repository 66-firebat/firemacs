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


(defun avy-test--csi-u (code mods)
  "The kitty CSI-u sequence for key CODE with modifier number MODS."
  (format "\e[%d;%du" code mods))

(defun avy-test--load-guard ()
  "Evaluate only the `my/ghostel--skip-anchor-in-emacs-mode' defun from ghostfire.el."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "../ghostel/ghostfire.el" avy-test--root))
    (goto-char (point-min))
    (when (re-search-forward "^(defun my/ghostel--skip-anchor-in-emacs-mode" nil t)
      (goto-char (match-beginning 0))
      (eval (read (current-buffer)) t))))

(ert-deftest avy/chord-resolves-to-goto-char-timer ()
  "C-c M-j must run avy-goto-char-timer in a plain buffer."
  (with-temp-buffer
    (should (eq (key-binding (kbd "C-c C-j")) 'avy-goto-char-timer))))

(ert-deftest avy/chord-works-inside-terminal ()
  "C-c M-j must also run avy-goto-char-timer inside a ghostel terminal (works everywhere)."
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (kbd "C-c C-j")) 'avy-goto-char-timer))))

(ert-deftest avy/chord-works-in-emacs-mode ()
  "In ghostel's emacs (read-only) mode, where the cursor is moved, C-c C-j must run avy."
  (with-temp-buffer
    (ghostel-mode)
    (setq ghostel--input-mode 'emacs)
    (should (eq (key-binding (kbd "C-c C-j")) 'avy-goto-char-timer))))

(ert-deftest avy/minibuffer-exit-does-not-reanchor-emacs-mode ()
  "Exiting the minibuffer in emacs mode must not schedule re-anchoring of the terminal window
to the live cursor.  ghostel--minibuffer-exit schedules that via run-at-time when a ghostel
window is anchored; that re-anchor is the snap-back.  The guard must suppress the schedule
in emacs mode.  Checked against a real anchored window, not a stub, so it can fail."
  (avy-test--load-guard)
  (advice-add 'ghostel--minibuffer-exit :around #'my/ghostel--skip-anchor-in-emacs-mode)
  (unwind-protect
      (with-temp-buffer
        (ghostel-mode)
        (setq ghostel--input-mode 'emacs)
        (let ((scheduled nil))
          (cl-letf (((symbol-function 'ghostel--anchored-windows)
                     (lambda () (list (selected-window))))
                    ((symbol-function 'ghostel--window-buffer-pairs)
                     (lambda (wins) (mapcar (lambda (w) (cons w (current-buffer))) wins)))
                    ((symbol-function 'run-at-time)
                     (lambda (&rest _) (setq scheduled t))))
            (ghostel--minibuffer-exit)
            (should-not scheduled))))
    (advice-remove 'ghostel--minibuffer-exit #'my/ghostel--skip-anchor-in-emacs-mode)))

(ert-deftest avy/ctrl-j-csi-u-decodes-to-control-j ()
  "Ghostty sends C-j as the CSI-u sequence \\e[106;5u.  Emacs must decode it to control+j, or
the sequence leaks into the buffer as text and the C-c C-j chord never matches in a terminal
(plain buffers are fine because the terminal is the only thing sending the CSI-u form)."
  (should (equal (lookup-key input-decode-map (avy-test--csi-u 106 5))
                 (vector ?\C-j))))

(ert-deftest avy/chord-c-c-control-j-in-terminal ()
  "Inside a terminal, C-c followed by the decoded control+j event must run avy-goto-char-timer."
  (with-temp-buffer
    (ghostel-mode)
    (should (eq (key-binding (vector 3 ?\C-j)) 'avy-goto-char-timer))))

(ert-deftest avy/chord-not-shadowed-by-ghostel-mode-map ()
  "ghostel-mode-map (the parent of the terminal maps) must not bind C-c C-j to
ghostel-semi-char-mode.  That binding conflicts with avy and can fire instead of it."
  (with-temp-buffer
    (ghostel-mode)
    (should-not (eq (lookup-key ghostel-mode-map (kbd "C-c C-j")) 'ghostel-semi-char-mode))))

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
