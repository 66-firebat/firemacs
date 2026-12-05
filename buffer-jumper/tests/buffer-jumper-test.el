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

(provide 'buffer-jumper-test)
;;; buffer-jumper-test.el ends here
