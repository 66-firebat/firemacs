;;; keybinds-location-test.el --- keybinds must live in keybinds.el -*- lexical-binding: t; -*-
;;
;; Flags any key binding defined outside keybinds.el.
;;
;; Detection uses the Emacs reader (scripts/keybinds-extract.el), not grep, so
;; it sees real forms and ignores comments and strings.
;;
;; The LEGACY allowlist records the bindings that still live in other files.
;; Those are known debt, to be moved into keybinds.el.  The test fails on any
;; binding that is in a non-allowlisted file, or on a legacy binding that has
;; moved (so the allowlist shrinks as you clean up).

(require 'ert)
(require 'cl-lib)

(defconst keybinds-location--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name))))
  "Repository root (contains keybinds.el).")

(defconst keybinds-location--extract
  (expand-file-name "scripts/keybinds-extract.el" keybinds-location--root))

(defconst keybinds-location--legacy-allowlist
  ;; Files that still hold bindings, with the number of bindings each holds.
  ;; Shrink this as bindings move into keybinds.el.  Never grow it.
  '(("completion.el"        . 7)
    ("ghostel/ghostfire.el" . 12)
    ("tabline.el"           . 3))
  "Non-keybinds.el files allowed to hold bindings (known debt).")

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

(ert-deftest keybinds-location/no-new-scattered-bindings ()
  "No binding exists outside keybinds.el beyond the legacy allowlist."
  (let ((found (keybinds-location--scan)))
    (dolist (entry found)
      (let* ((file (car entry)) (n (cdr entry))
             (allowed (cdr (assoc file keybinds-location--legacy-allowlist))))
        (unless (equal file "keybinds.el")
          (should (and allowed (<= n allowed)))
          )))))

(ert-deftest keybinds-location/legacy-allowlist-is-current ()
  "The allowlist matches reality: a file that no longer holds bindings is removed."
  (let ((found (keybinds-location--scan)))
    (dolist (entry keybinds-location--legacy-allowlist)
      (should (assoc (car entry) found)))))

(ert-deftest keybinds-location/keybinds-file-exists ()
  "keybinds.el is the single home for bindings."
  (should (file-exists-p (expand-file-name "keybinds.el" keybinds-location--root))))

(provide 'keybinds-location-test)
;;; keybinds-location-test.el ends here
