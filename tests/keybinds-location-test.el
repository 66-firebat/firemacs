;;; keybinds-location-test.el --- keybinds must live in keybinds.el -*- lexical-binding: t; -*-
;;
;; Fails on ANY key binding defined outside keybinds.el in this repository's own
;; files.  There is no allowlist.
;;
;; Submodules (oil-buffer, xenops, site-lisp/*) are packages with their own
;; default keymaps, so they are scanned and REPORTED but never fail the test.
;; Submodules are found from the git index (mode 160000 gitlinks), not from
;; .gitmodules or `git ls-files --recurse-submodules': a gitlink missing from
;; .gitmodules (site-lisp/posframe) is silently skipped by the latter.  Their
;; files are read from disk, and an uninitialized (empty) submodule is reported.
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

(defun keybinds-location--git (&rest args)
  "Run git ARGS at the repository root and return its output lines."
  (with-temp-buffer
    (let ((default-directory keybinds-location--root))
      (unless (zerop (apply #'call-process "git" nil t nil args))
        (error "git %s failed: %s" (string-join args " ") (buffer-string))))
    (split-string (buffer-string) "\n" t)))

(defun keybinds-location--test-file-p (file)
  "Non-nil when FILE (repo-relative) is excluded from scanning."
  (string-match-p "\\`\\(elpa\\|patches\\|tests\\)/" file))

(defun keybinds-location--own-files ()
  "Tracked .el files of this repository itself (submodule contents excluded)."
  (cl-remove-if #'keybinds-location--test-file-p
                (keybinds-location--git "ls-files" "*.el")))

(defun keybinds-location--submodules ()
  "Paths of every submodule gitlink in the index, mapped in .gitmodules or not."
  (delq nil (mapcar (lambda (line)
                      (when (string-match "\\`160000 [0-9a-f]+ [0-9]+\t\\(.+\\)\\'" line)
                        (match-string 1 line)))
                    (keybinds-location--git "ls-files" "-s"))))

(defun keybinds-location--submodule-files (submodule)
  "Repo-relative .el files on disk in SUBMODULE, skipping its test directories."
  (let ((dir (expand-file-name submodule keybinds-location--root)))
    (when (file-directory-p dir)
      (cl-remove-if
       (lambda (f) (string-match-p "\\(\\`\\|/\\)\\(\\.git\\|tests?\\)/" f))
       (mapcar (lambda (f) (file-relative-name f keybinds-location--root))
               (directory-files-recursively dir "\\.el\\'"))))))

(defun keybinds-location--scan (files)
  "Return the bindings FILES make, as a list of (FILE LINE KEY COMMAND).
Runs the extractor in a subprocess so the test process stays clean."
  (when files
    (let ((default-directory keybinds-location--root)
          rows)
      (with-temp-buffer
        (unless (zerop (apply #'call-process "emacs" nil (list t nil) nil
                              "--batch" "-Q" "-l" keybinds-location--extract
                              "-f" "keybinds-run-args" files))
          (error "keybinds extractor failed"))
        (dolist (line (split-string (buffer-string) "\n" t))
          (let ((cols (split-string line "\t")))
            (when (= (length cols) 5)
              (push (list (nth 3 cols) (string-to-number (nth 4 cols))
                          (nth 0 cols) (nth 1 cols))
                    rows)))))
      (nreverse rows))))

(defun keybinds-location--format (rows)
  "Render ROWS from `keybinds-location--scan' one per line."
  (mapconcat (lambda (r) (apply #'format "  %s:%d  %s -> %s" r)) rows "\n"))

(ert-deftest keybinds-location/no-bindings-outside-keybinds ()
  "Every key binding in this repository's own files is in keybinds.el."
  (let ((offenders (cl-remove-if (lambda (r) (equal (car r) "keybinds.el"))
                                 (keybinds-location--scan
                                  (keybinds-location--own-files)))))
    (when offenders
      (message "Bindings outside keybinds.el:\n%s"
               (keybinds-location--format offenders)))
    (should-not offenders)))

(ert-deftest keybinds-location/submodule-bindings-report ()
  "Report bindings made inside submodules.  Report only: this never fails."
  (let ((submodules (keybinds-location--submodules)))
    (should submodules)
    (dolist (sub submodules)
      (let ((files (keybinds-location--submodule-files sub)))
        (if (null files)
            (message "keybinds: submodule %s has no .el files on disk (uninitialized?)" sub)
          (let ((rows (keybinds-location--scan files)))
            (message "keybinds: submodule %s: %d binding(s)%s" sub (length rows)
                     (if rows (concat "\n" (keybinds-location--format rows)) ""))))))))

(ert-deftest keybinds-location/keybinds-file-exists ()
  "keybinds.el is the single home for bindings."
  (should (file-exists-p (expand-file-name "keybinds.el" keybinds-location--root))))

(provide 'keybinds-location-test)
;;; keybinds-location-test.el ends here
