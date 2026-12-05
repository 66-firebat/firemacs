;;; emacsify-extract.el --- list every keybinding written in the config -*- lexical-binding: t; -*-
;;
;; Reads each config file with the Emacs reader (not regexes), so it sees every
;; key inside multi-line `general-def' / `define-key' / leader blocks.
;;
;; Output: one TSV line per binding:  FILE  LINE  FORM  STATE  KEY  COMMAND
;; Run via scripts-emacsify-audit.sh; do not hand-edit the generated output.

(defvar emacsify--forms
  '(general-def define-key global-set-key keymap-set
    evil-define-key evil-define-key* general-define-key define-keymap leader)
  "Forms whose arguments are key/command pairs.")

(defvar emacsify--rows nil "Accumulated TSV rows, newest first.")

(defun emacsify--cmd (x)
  "Reduce a command designator X to its command symbol.
Handles `(cmd :which-key ...)', `(\'cmd ...)', and plain symbols."
  (cond ((and (consp x) (memq (car x) '(quote function)))
         (emacsify--cmd (cadr x)))
        ((consp x) (emacsify--cmd (car x)))
        (t (emacsify--str x))))

(defun emacsify--str (x)
  "Compact printable form of a command/key designator X."
  (cond ((null x) "nil")
        ((symbolp x) (symbol-name x))
        ((stringp x) x)
        ((vectorp x) (format "%S" x))
        ((and (consp x) (memq (car x) '(quote function)))
         (emacsify--str (cadr x)))
        ((consp x) (format "%S" x))
        (t (format "%S" x))))

(defun emacsify--push (file line form state key cmd)
  (push (list file line form state key cmd) emacsify--rows))

(defun emacsify--pairs (file line form state args)
  "Walk ARGS as KEY CMD pairs, honouring inline :keymaps options."
  (while args
    (let ((k (car args)))
      (cond
       ((keywordp k)
        (when (eq k :keymaps)
          (setq state (emacsify--str (cadr args))))
        (setq args (cddr args)))
       ((or (stringp k) (vectorp k))
        (emacsify--push file line form state
                        (emacsify--str k)
                        (emacsify--cmd (cadr args)))
        (setq args (cddr args)))
       (t (setq args (cdr args)))))))

(defun emacsify--scan (file line form)
  "If FORM is a binding form, record its key/command pairs at LINE."
  (let ((head (car form)))
    (when (memq head emacsify--forms)
      (let* ((args (cdr form))
             ;; leader: every key is under the leader prefix
             ;; general-def's first argument is a state list like '(normal visual)
             ;; or a keymap; `:keymaps' is passed as an option.
             (state (if (eq head 'leader)
                        "leader"
                      (if (eq head 'general-def)
                        (let ((s (car args)))
                          (cond ((and (consp s) (eq (car s) 'quote))
                                 (emacsify--str (cadr s)))
                                ((keywordp s) "")
                                (t (emacsify--str s))))
                      ""))))
        (emacsify--pairs file line (symbol-name head) state
                         (if (eq head 'general-def)
                             (if (keywordp (car args)) args (cdr args))
                           args))))))

(defun emacsify--walk (file line form)
  "Scan FORM and every sub-form, reporting all at LINE.
Tolerates dotted/improper lists and non-list atoms, which appear in ordinary
Elisp (e.g. `(a . b)' pairs), without aborting the walk."
  (when (consp form)
    (when (symbolp (car form))
      (emacsify--scan file line form))
    (let ((tail (cdr form)))
      (while (consp tail)
        (when (consp (car tail))
          (emacsify--walk file line (car tail)))
        (setq tail (cdr tail))))))

(defun emacsify--file (file)
  (with-temp-buffer
    (insert-file-contents file)
    (emacs-lisp-mode)
    (goto-char (point-min))
    (condition-case nil
        (while t
          (forward-comment (point-max))
          (let ((line (line-number-at-pos (point)))
                (form (read (current-buffer))))
            (emacsify--walk file line form)))
      (end-of-file nil))))

(defun emacsify-run (files)
  "Extract every binding in FILES.  One bad file is reported and skipped."
  (setq emacsify--rows nil)
  (dolist (f (or files command-line-args-left))
    (condition-case err
        (emacsify--file f)
      (error (message "emacsify: skipped %s: %S" f err))))
  (dolist (r (reverse emacsify--rows))
    (princ (mapconcat (lambda (x) (format "%s" x)) r "\t"))
    (terpri)))


;;; emacsify-extract.el ends here

(defun emacsify-run-args ()
  "Batch entry point: extract every file given as a command-line argument."
  (emacsify-run command-line-args-left))
(provide 'emacsify-extract)
