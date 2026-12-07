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
;; Behaviour: always confirm; kill the buffer (a terminal's process too);
;; then switch to the previous buffer in MRU order.

(defun buffer-jumper-test--load ()
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir)
        nil 'nomessage))

(ert-deftest buffer-jumper/kill-removes-buffer ()
  "Killing confirms, then the buffer is gone."
  (buffer-jumper-test--load)
  (let ((buf (generate-new-buffer "bj-kill-target")))
    (with-current-buffer buf
      (set-buffer-modified-p nil))
    (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t))
              ((symbol-function 'y-or-n-p) (lambda (_) t)))
      (with-current-buffer buf (buffer-jumper-kill)))
    (should-not (buffer-live-p buf))))

(ert-deftest buffer-jumper/kill-asks-every-time ()
  "The confirmation is asked even for an unmodified buffer."
  (buffer-jumper-test--load)
  (let ((buf (generate-new-buffer "bj-kill-ask"))
        (asked nil))
    (cl-letf (((symbol-function 'yes-or-no-p)
               (lambda (_) (setq asked t) nil))
              ((symbol-function 'y-or-n-p)
               (lambda (_) (setq asked t) nil)))
      (with-current-buffer buf (buffer-jumper-kill)))
    (should asked)
    (should (buffer-live-p buf))))

(ert-deftest buffer-jumper/kill-declined-keeps-buffer ()
  "Answering no at the confirmation leaves the buffer alive."
  (buffer-jumper-test--load)
  (let ((buf (generate-new-buffer "bj-kill-no")))
    (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) nil))
              ((symbol-function 'y-or-n-p) (lambda (_) nil)))
      (with-current-buffer buf (buffer-jumper-kill)))
    (should (buffer-live-p buf))
    (kill-buffer buf)))

(ert-deftest buffer-jumper/kill-switches-to-previous-buffer ()
  "After killing, the window shows the previous buffer in MRU order."
  (buffer-jumper-test--load)
  (let* ((prev (generate-new-buffer "bj-prev"))
         (cur  (generate-new-buffer "bj-cur")))
    (switch-to-buffer prev)
    (switch-to-buffer cur)
    (cl-letf (((symbol-function 'yes-or-no-p) (lambda (_) t))
              ((symbol-function 'y-or-n-p) (lambda (_) t)))
      (with-current-buffer cur (buffer-jumper-kill)))
    (should-not (buffer-live-p cur))
    (should (eq (window-buffer (selected-window)) prev))
    (kill-buffer prev)))

(ert-deftest buffer-jumper/kill-clears-the-echo-area ()
  "After a confirmed kill the echo area is cleared immediately.
`y-or-n-p' leaves its prompt (\"Kill buffer X? (y or n) y\") in the echo area,
and Emacs only clears it on the NEXT command's redisplay. Because the kill
switches to the previous buffer, that stale prompt is briefly drawn over the
buffer you land in. The kill must clear it explicitly with `message nil'."
  (buffer-jumper-test--load)
  (let ((buf (generate-new-buffer "bj-kill-echo"))
        (nil-message-called nil))
    ;; Intercept only the clearing call; stub y-or-n-p so `message' is not used
    ;; to draw the prompt (y-or-n-p is a C primitive that would bypass us).
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t))
              ((symbol-function 'message)
               (lambda (fmt &rest _)
                 (when (or (null fmt) (equal fmt ""))
                   (setq nil-message-called t))
                 nil)))
      (with-current-buffer buf (buffer-jumper-kill)))
    (should-not (buffer-live-p buf))
    (should nil-message-called)))

(ert-deftest buffer-jumper/kill-declined-does-not-clear-the-echo-area ()
  "Answering no leaves the buffer alive; nothing to clear."
  (buffer-jumper-test--load)
  (let ((buf (generate-new-buffer "bj-kill-echo-no"))
        (cleared nil))
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) nil))
              ((symbol-function 'message)
               (lambda (fmt &rest _) (when (or (null fmt) (equal fmt ""))
                                       (setq cleared t)) nil)))
      (with-current-buffer buf (buffer-jumper-kill)))
    (should-not cleared)
    (should (buffer-live-p buf))
    (kill-buffer buf)))

(ert-deftest buffer-jumper/kill-asks-for-modified-buffer ()
  "A buffer with unsaved changes is asked about, and declining keeps it."
  (buffer-jumper-test--load)
  (let ((buf (generate-new-buffer "bj-kill-modified"))
        (asked nil))
    (with-current-buffer buf
      (insert "unsaved text")
      (set-buffer-modified-p t))
    (cl-letf (((symbol-function 'y-or-n-p)
               (lambda (_) (setq asked t) nil)))
      (with-current-buffer buf (buffer-jumper-kill)))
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
