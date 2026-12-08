;;; titlebar-test.el --- window title (OSC 2) tests -*- lexical-binding: t; -*-
;;
;; Emacs never sends an OSC 2 window-title sequence for TTY frames, so a
;; terminal like Ghostty keeps its own default title.  This plugin builds the
;; "BUFFER : DEFAULT-DIRECTORY" string Emacs wants and pushes it to the terminal
;; as OSC 2.

;;; Code:

(require 'ert)

(ert-deftest titlebar/format-is-buffer-colon-directory ()
  "The title is \"buffername : default-directory\"."
  (with-temp-buffer
    (setq buffer-file-name nil)
    (rename-buffer "SOME-BUFFER" t)
    (setq default-directory "/tmp/example/")
    (should (equal (titlebar--format) "SOME-BUFFER : /tmp/example/"))))

(ert-deftest titlebar/format-tracks-buffer-name ()
  "Renaming the buffer changes the title's left half."
  (with-temp-buffer
    (setq default-directory "/home/x/")
    (rename-buffer "ONE" t)
    (should (equal (titlebar--format) "ONE : /home/x/"))
    (rename-buffer "TWO" t)
    (should (equal (titlebar--format) "TWO : /home/x/"))))

(ert-deftest titlebar/format-tracks-default-directory ()
  "Changing `default-directory' changes the title's right half."
  (with-temp-buffer
    (rename-buffer "BUF" t)
    (setq default-directory "/a/")
    (should (equal (titlebar--format) "BUF : /a/"))
    (setq default-directory "/b/c/")
    (should (equal (titlebar--format) "BUF : /b/c/"))))

(ert-deftest titlebar/osc-sequence-is-well-formed ()
  "The emitted sequence is ESC ] 2 ; TITLE BEL (Ghostty's OSC 2 form)."
  (with-temp-buffer
    (rename-buffer "B" t)
    (setq default-directory "/d/")
    (should (equal (titlebar--osc-string) "\e]2;B : /d/\a"))))

(ert-deftest titlebar/control-chars-are-stripped ()
  "Control characters in the title cannot break the escape sequence."
  (with-temp-buffer
    (rename-buffer "we\aird" t)
    (setq default-directory "/x/")
    (let ((s (titlebar--osc-string)))
      ;; Only the leading ESC and the trailing BEL may be control chars.
      (should (equal (substring s 0 4) "\e]2;"))
      (should (equal (aref s (1- (length s))) ?\a))
      (should-not (string-match-p "[\a\e]" (substring s 4 -1))))))

(ert-deftest titlebar/send-writes-osc-to-terminal ()
  "`titlebar-update' sends the OSC string to the terminal."
  (with-temp-buffer
    (rename-buffer "T" t)
    (setq default-directory "/y/")
    (let ((titlebar--last-title nil) sent)
      (cl-letf (((symbol-function 'send-string-to-terminal)
                 (lambda (s) (setq sent s))))
        (titlebar-update))
      (should (equal sent "\e]2;T : /y/\a")))))

(ert-deftest titlebar/unchanged-title-is-not-resent ()
  "An unchanged title is not re-emitted, so post-command does no extra work."
  (with-temp-buffer
    (rename-buffer "SAME" t)
    (setq default-directory "/z/")
    (let ((titlebar--last-title nil) (count 0))
      (cl-letf (((symbol-function 'send-string-to-terminal)
                 (lambda (_s) (cl-incf count))))
        (titlebar-update)
        (titlebar-update)
        (titlebar-update))
      (should (= count 1))
      ;; A real change sends again.
      (setq default-directory "/other/")
      (cl-letf (((symbol-function 'send-string-to-terminal)
                 (lambda (_s) (cl-incf count))))
        (titlebar-update))
      (should (= count 2)))))

(ert-deftest titlebar/hook-function-accepts-an-argument ()
  "The change hook tolerates the argument the window hooks pass.
`window-buffer-change-functions' and `window-selection-change-functions' call
their functions with a FRAME argument, so a zero-arity function errors on every
window change (seen as \"wrong-number-of-arguments\" muted by safe_call)."
  (should (fboundp 'titlebar--on-buffer-change))
  (should (condition-case nil
              (progn (titlebar--on-buffer-change (selected-frame)) t)
            (error nil))))

(provide 'titlebar-test)
;;; titlebar-test.el ends here
