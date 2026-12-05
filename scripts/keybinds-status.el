;;; keybinds-status.el --- status of each binding vs stock Emacs -*- lexical-binding: t; -*-
;;
;; Reads TSV on stdin lines "KEY<TAB>COMMAND<TAB>MAP<TAB>FILE<TAB>LINE" (from
;; keybinds-extract.el) and prints the same rows with a STATUS column:
;;   free        - unbound in stock Emacs (-Q); nothing overridden
;;   overrides   - bound in stock Emacs to a different command
;;   same        - bound in stock Emacs to the same command
;; The stock lookup runs with `emacs -Q` so the config cannot affect it.

(defun kbstatus--stock (key)
  "Command bound to KEY in the global map of a clean Emacs, or nil."
  (let ((cmd (key-binding (kbd key) t)))
    (cond ((null cmd) nil)
          ((keymapp cmd) 'prefix)
          (t cmd))))

(defun kbstatus-run ()
  "Read TSV rows from stdin and print them with a STATUS column."
  (let ((lines nil))
    (while-let ((line (ignore-errors (read-string ""))))
      (push line lines))
    (dolist (line (nreverse lines))
      (when (string-match-p "\t" line)
        (let* ((f (split-string line "\t"))
               (key (nth 0 f)) (cmd (nth 1 f))
               (stock (kbstatus--stock key))
               (status (cond ((null stock) "free")
                             ((eq stock 'prefix) "overrides-prefix")
                             ((string= (format "%s" stock) cmd) "same")
                             (t "overrides"))))
          (princ (format "%s\t%s\t%s\t%s\t%s\t%s\t%s\n"
                         key cmd (nth 2 f) (nth 3 f) (nth 4 f)
                         status (if (or (null stock) (eq stock 'prefix)) "-" (format "%s" stock)))))))))

(provide 'keybinds-status)
;;; keybinds-status.el ends here
