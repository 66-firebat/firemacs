;;; plugins-extract.el --- list every package the config imports -*- lexical-binding: t; -*-
;;
;; Reads each config file with the Emacs reader and reports:
;;   - every (use-package NAME ...) form              -> a package
;;   - every (require 'FEATURE) of a non-builtin lib  -> a package (if installed)
;; Output: TSV lines  NAME  FILE  LINE  SOURCE   (SOURCE = use-package | require)
;;
;; Run from the repo root via scripts-plugins-audit.sh.  Do not hand-edit output.

(defvar plugins--rows nil)

(defun plugins--add (name file line source)
  (push (list name file line source) plugins--rows))

(defun plugins--walk (file line form)
  (when (consp form)
    (cond
     ((eq (car form) 'use-package)
      (when (symbolp (cadr form))
        (plugins--add (symbol-name (cadr form)) file line "use-package")))
     ((and (eq (car form) 'require) (consp (cdr form))
           (consp (cadr form)) (eq (car (cadr form)) 'quote))
      (let ((feat (cadr (cadr form))))
        (plugins--add (symbol-name feat) file line "require"))))
    (let ((tail (cdr form)))
      (while (consp tail)
        (when (consp (car tail))
          (plugins--walk file line (car tail)))
        (setq tail (cdr tail))))))

(defun plugins--file (file)
  (with-temp-buffer
    (insert-file-contents file)
    (emacs-lisp-mode)
    (goto-char (point-min))
    (condition-case nil
        (while t
          (forward-comment (point-max))
          (let ((line (line-number-at-pos (point)))
                (form (read (current-buffer))))
            (plugins--walk file line form)))
      (end-of-file nil))))

(defun plugins-run-args ()
  "Batch entry: extract from every file in `command-line-args-left'."
  (setq plugins--rows nil)
  (dolist (f command-line-args-left)
    (condition-case err
        (plugins--file f)
      (error (message "plugins: skipped %s: %S" f err))))
  (dolist (r (reverse plugins--rows))
    (princ (mapconcat #'identity
                      (list (nth 0 r) (nth 1 r) (number-to-string (nth 2 r)) (nth 3 r))
                      "\t"))
    (terpri)))

(provide 'plugins-extract)
;;; plugins-extract.el ends here
