;;; keybinds-location-test.el --- keybinds must live in keybinds.el -*- lexical-binding: t; -*-
;;
;; Fails on ANY key binding defined outside keybinds.el.  There is no allowlist.
;;
;; Detection uses the Emacs reader (scripts/keybinds-extract.el), not grep, so
;; comments and strings are ignored and only real binding forms count.

(require 'ert)
(require 'cl-lib)

(defconst keybinds-location--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name))))
  "Repository root (contains keybinds.el).")

(defconst keybinds-location--extract
  (expand-file-name "scripts/keybinds-extract.el" keybinds-location--root))

(defun keybinds-location--scan ()
  "Return a list of (FILE . COUNT) for every file that defines a binding.
Runs the extractor in a subprocess so the test process stays clean."
  (let* ((files (cl-remove-if
                 (lambda (f) (string-match-p "\\`\\(elpa\\|patches\\|tests\\)/" f))
                 (split-string
                  (shell-command-to-string
                   (format "cd %s && git ls-files '*.el'"
                           (shell-quote-argument keybinds-location--root)))
                  "\n" t)))
         (out (with-temp-buffer
                (apply #'call-process "emacs" nil t nil
                       "--batch" "-l" keybinds-location--extract
                       "-f" "keybinds-run-args" files)
                (buffer-string)))
         (counts (make-hash-table :test 'equal)))
    (dolist (line (split-string out "\n" t))
      (let ((f (nth 3 (split-string line "\t"))))
        (when f (puthash f (1+ (gethash f counts 0)) counts))))
    (let (result)
      (maphash (lambda (k v) (push (cons k v) result)) counts)
      (sort result (lambda (a b) (string< (car a) (car b)))))))

(ert-deftest keybinds-location/no-bindings-outside-keybinds ()
  "Every key binding is in keybinds.el.  Any binding elsewhere fails the test."
  (let* ((found (keybinds-location--scan))
         (offenders (cl-remove-if (lambda (e) (equal (car e) "keybinds.el")) found)))
    (should-not offenders)))

(ert-deftest keybinds-location/keybinds-file-exists ()
  "keybinds.el is the single home for bindings."
  (should (file-exists-p (expand-file-name "keybinds.el" keybinds-location--root))))

(provide 'keybinds-location-test)
;;; keybinds-location-test.el ends here
