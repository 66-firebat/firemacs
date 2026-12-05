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

(provide 'buffer-jumper-test)
;;; buffer-jumper-test.el ends here
