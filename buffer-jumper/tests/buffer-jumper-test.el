;;; buffer-jumper-test.el --- ERT tests for buffer-jumper -*- lexical-binding: t; -*-
;;
;; Plugin-specific tests.  Config-wide checks live in ../../tests/.
;; Run with:  buffer-jumper/tests/run.sh   (headless: emacs --batch)

(require 'ert)

(defconst buffer-jumper-test--dir
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory containing this test file.")

(defconst buffer-jumper-test--plugin-dir
  (expand-file-name ".." buffer-jumper-test--dir)
  "The buffer-jumper plugin directory (contains buffer-jumper.el).")

;; Placeholder so the suite runs before the plugin exists.  Real tests are
;; added with each step; see PLAN.md.
(ert-deftest buffer-jumper/plugin-directory-exists ()
  "The plugin directory is where the tests expect it."
  (should (file-directory-p buffer-jumper-test--plugin-dir)))

;; The tab keys are defined in keybinds.el, applied by init.el.  The plugin
;; must provide its feature so keybinds.el's with-eval-after-load fires.
(ert-deftest buffer-jumper/feature-provided ()
  "The plugin provides `buffer-jumper' (keybinds.el depends on this name)."
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir)
        nil 'nomessage)
  (should (featurep 'buffer-jumper)))

(ert-deftest buffer-jumper/defaults ()
  "Each defcustom has the documented default."
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir) nil 'nomessage)
  (should (= buffer-jumper-picker-initial-rank 2))
  (should (equal buffer-jumper-exclude-buffers '("*scratch*" "*Messages*"))))

(ert-deftest buffer-jumper/exclude-option-drives-picker-buffers ()
  "buffer-jumper-exclude-buffers really removes buffers from the picker list."
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir) nil 'nomessage)
  (let ((buffer-jumper-exclude-buffers '("*scratch*")))
    (should-not (member "*scratch*"
                        (mapcar (lambda (it) (buffer-name (plist-get it :buffer)))
                                (buffer-jumper--picker-items)))))
  (let ((buffer-jumper-exclude-buffers nil))
    (should (member "*scratch*"
                    (mapcar (lambda (it) (buffer-name (plist-get it :buffer)))
                            (buffer-jumper--picker-items))))))

;; ── Kill (C-c C-k) ─────────────────────────────────────────────────────────
;; C-c C-k is bound straight to the stock `kill-buffer'.  buffer-jumper no
;; longer defines a kill command: stock kill-buffer already prompts with
;; completing-read, extra-confirms for unsaved changes and for live processes,
;; and repopulates the window itself (replace-buffer-in-windows).  The old
;; custom command's "always y-or-n-p" wrapper actually made it LESS safe, since
;; one y answer then killed a modified buffer with no further check.

(defun buffer-jumper-test--load ()
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir)
        nil 'nomessage))

(ert-deftest buffer-jumper/kill-command-is-not-defined-here ()
  "buffer-jumper provides no kill command; the stock command is used."
  (should-not (fboundp 'buffer-jumper-kill)))

(ert-deftest buffer-jumper/stock-kill-buffer-replaces-the-window-buffer ()
  "Stock kill-buffer repopulates the window, so no switch wrapper is needed.
This pins the Emacs behaviour buffer-jumper relies on."
  (let* ((prev (generate-new-buffer "bj-prev"))
         (cur  (generate-new-buffer "bj-cur")))
    (switch-to-buffer prev)
    (switch-to-buffer cur)
    (kill-buffer cur)
    (should-not (buffer-live-p cur))
    (should (eq (window-buffer (selected-window)) prev))
    (kill-buffer prev)))

(ert-deftest buffer-jumper/stock-kill-asks-about-modified-buffers ()
  "Stock kill-buffer protects unsaved work on the INTERACTIVE path.
A modified buffer makes kill-buffer ask before discarding changes; declining
keeps the buffer alive.  `kill-buffer--possibly-save' is the internal ask.
Non-interactive `kill-buffer' calls never prompt -- that is Emacs behaviour, not
a gap this change introduces."
  (let ((buf (generate-new-buffer "bj-modified"))
        (asked nil))
    (with-current-buffer buf
      (insert "unsaved text")
      (set-buffer-modified-p t))
    (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) (setq asked t) nil))
              ((symbol-function 'y-or-n-p) (lambda (_) (setq asked t) nil))
              ((symbol-function 'read-from-minibuffer)
               (lambda (&rest _) (setq asked t) "no"))
              ((symbol-function 'read-string)
               (lambda (&rest _) (setq asked t) "no")))
      (with-current-buffer buf
        (kill-buffer--possibly-save buf)))
    (should asked)
    (should (buffer-live-p buf))
    (kill-buffer buf)))

;; ── Jump labels (vai) ──────────────────────────────────────────────────────

(ert-deftest buffer-jumper/vai-is-available ()
  "vai.el is installed: buffer-jumper can load it (the labels depend on it)."
  (should (require 'vai nil t)))

(ert-deftest buffer-jumper/label-for-buffer-uses-vai ()
  "A buffer's label is the vai label for its MRU rank, in the tab bar."
  (buffer-jumper-test--load)
  (buffer-jumper-check-vai)
  (should (equal (buffer-jumper-label 1) "aa"))
  (should (equal (buffer-jumper-label 2) "ss")))

(ert-deftest buffer-jumper/missing-vai-warns-and-disables-labels ()
  "If vai is missing, buffer-jumper warns once and labels fall back to none."
  (buffer-jumper-test--load)
  (let ((warned nil))
    (cl-letf (((symbol-function 'require)
               (lambda (feat &rest _)
                 (if (eq feat 'vai) nil (funcall #'require feat)))))
      (cl-letf (((symbol-function 'display-warning)
                 (lambda (&rest _) (setq warned t))))
        (buffer-jumper-check-vai)))
    (should warned)
    (should-not (buffer-jumper-labels-enabled-p))))

(provide 'buffer-jumper-test)
;;; buffer-jumper-test.el ends here
