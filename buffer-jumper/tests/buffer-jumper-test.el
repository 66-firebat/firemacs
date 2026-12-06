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

(ert-deftest buffer-jumper/tab-keys-bound ()
  "Tab cycling keys are bound to the plugin functions, via keybinds.el."
  (let ((repo (expand-file-name ".." buffer-jumper-test--plugin-dir)))
    (load (expand-file-name "init.el" repo) nil 'nomessage))
  (should (eq (lookup-key tabline-mode-map (kbd "C-<tab>")) 'my/tabline-forward))
  (should (eq (lookup-key tabline-mode-map (kbd "<M-tab>")) 'my/tabline-forward))
  (should (eq (lookup-key tabline-mode-map (kbd "C-S-<iso-lefttab>")) 'my/tabline-backward)))

;; ── Configuration (defcustoms) ─────────────────────────────────────────────

(ert-deftest buffer-jumper/defaults ()
  "Each defcustom has the documented default."
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir) nil 'nomessage)
  (should (eq buffer-jumper-tabline-enable t))
  (should (= buffer-jumper-picker-initial-rank 2))
  (should (equal buffer-jumper-exclude-buffers '("*scratch*" "*Messages*"))))

(ert-deftest buffer-jumper/group-exists ()
  "The customization group `buffer-jumper' is defined."
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir) nil 'nomessage)
  (should (get 'buffer-jumper 'custom-group)))

(ert-deftest buffer-jumper/tabline-disabled-by-option ()
  "With buffer-jumper-tabline-enable nil, the tabline is not enabled."
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir) nil 'nomessage)
  (let ((buffer-jumper-tabline-enable nil))
    (buffer-jumper-apply-tabline-setting)
    (should-not tabline-mode)))

(ert-deftest buffer-jumper/tabline-enabled-by-option ()
  "With buffer-jumper-tabline-enable t, the tabline is enabled."
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir) nil 'nomessage)
  (let ((buffer-jumper-tabline-enable t))
    (buffer-jumper-apply-tabline-setting)
    (should tabline-mode)))

(ert-deftest buffer-jumper/exclude-option-drives-visible-buffers ()
  "buffer-jumper-exclude-buffers really removes buffers from the tab list."
  (load (expand-file-name "buffer-jumper.el" buffer-jumper-test--plugin-dir) nil 'nomessage)
  (let ((buffer-jumper-exclude-buffers '("*scratch*")))
    (should-not (member "*scratch*"
                        (mapcar #'buffer-name (my/ct--visible-buffers)))))
  (let ((buffer-jumper-exclude-buffers nil))
    (should (member "*scratch*"
                    (mapcar #'buffer-name (my/ct--visible-buffers))))))

(provide 'buffer-jumper-test)
;;; buffer-jumper-test.el ends here
