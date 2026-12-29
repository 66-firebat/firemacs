;;; keybinds-extract.el --- list every key binding the config makes -*- lexical-binding: t; -*-
;;
;; Reads each file with the Emacs reader and reports every binding form:
;;   (define-key MAP KEY CMD)  (keymap-set MAP KEY CMD)  (global-set-key KEY CMD)
;;   (local-set-key KEY CMD)   (bind-key KEY CMD)
;;   (keymap-global-set KEY CMD)  (keymap-local-set KEY CMD)
;;   (evil-define-key[*] STATE MAP KEY CMD [KEY CMD]...)
;;   (use-package ... :bind (KEY . CMD) | ((KEY . CMD) ...))
;;   (defvar-keymap ... KEY CMD ...)
;; Output: TSV  KEY  COMMAND  MAP  FILE  LINE
;; KEY is the literal string passed to kbd/keymap-set; COMMAND is the symbol.
;; Keys/commands that are not literal (computed at runtime) are reported as "?".

(defvar keybinds--rows nil)

(defun keybinds--literal (x)
  "Return a printable string for a key form X, or \"?\" when not literal."
  (cond ((stringp x) x)
        ((and (consp x) (eq (car x) 'kbd) (stringp (cadr x))) (cadr x))
        ((and (consp x) (eq (car x) 'quote)) (format "%s" (cadr x)))
        ((symbolp x) (symbol-name x))
        (t "?")))

(defun keybinds--cmd (x)
  (cond ((and (consp x) (eq (car x) 'function)) (format "%s" (cadr x)))
        ((and (consp x) (eq (car x) 'quote)) (format "%s" (cadr x)))
        ((symbolp x) (symbol-name x))
        (t "?")))

(defun keybinds--map-label (m)
  "Readable name for the keymap argument M of define-key.
A bare symbol is kept as-is.  A local variable such as `map' inside a
`let' that builds a keymap cannot be named by the reader, so it is
reported as \"(anonymous keymap)\" rather than the misleading variable name."
  (cond ((symbolp m) (if (memq m '(map keymap)) "(anonymous keymap)" (symbol-name m)))
        (t (format "%s" m))))

(defun keybinds--adds-exceptions-p (var body)
  "True if BODY contains (add-to-list 'ghostel-keymap-exceptions VAR)."
  (let (found)
    (dolist (f body)
      (when (and (consp f) (eq (car f) 'add-to-list)
                 (let ((target (cadr f)))
                   (and (consp target) (eq (car target) 'quote)
                        (eq (cadr target) 'ghostel-keymap-exceptions)))
                 (eq (nth 2 f) var))
        (setq found t)))
    found))

(defun keybinds--add (key cmd map file line)
  (push (list key cmd map file line) keybinds--rows))

(defun keybinds--walk (file line form)
  (when (consp form)
    (let ((head (car form)))
      (cond
       ;; (define-key MAP KEY CMD) / (keymap-set MAP KEY CMD)
       ((and (memq head '(define-key keymap-set)) (>= (length form) 4))
        (keybinds--add (keybinds--literal (nth 2 form)) (keybinds--cmd (nth 3 form))
                       (keybinds--map-label (nth 1 form)) file line))
       ;; (global-set-key KEY CMD) / (local-set-key KEY CMD)
       ;; (keymap-global-set KEY CMD) / (keymap-local-set KEY CMD)
       ((and (memq head '(global-set-key local-set-key
                          keymap-global-set keymap-local-set))
             (>= (length form) 3))
        (keybinds--add (keybinds--literal (nth 1 form)) (keybinds--cmd (nth 2 form))
                       (if (memq head '(global-set-key keymap-global-set))
                           "global" "local")
                       file line))
       ;; (evil-define-key STATE MAP KEY CMD [KEY CMD]...), also evil-define-key*
       ((and (memq head '(evil-define-key evil-define-key*)) (>= (length form) 5))
        (let ((map (keybinds--map-label (nth 2 form)))
              (pairs (nthcdr 3 form)))
          (while (cdr pairs)
            (keybinds--add (keybinds--literal (car pairs)) (keybinds--cmd (cadr pairs))
                           map file line)
            (setq pairs (cddr pairs)))))
       ;; (dolist (K '("KEY" ...)) ... (add-to-list 'ghostel-keymap-exceptions K))
       ;; The keys are a quoted literal list; the add-to-list target is a variable,
       ;; so the list is read directly when the body adds to the exceptions var.
       ((and (eq head 'dolist) (consp (cadr form)) (consp (cdr (cadr form)))
             (let ((src (cadr (cadr form))))
               (and (consp src) (eq (car src) 'quote) (consp (cadr src)))))
        (let ((var (car (cadr form)))
              (keys (cadr (cadr (cadr form))))
              (body (cddr form)))
          (when (keybinds--adds-exceptions-p var body)
            (dolist (k keys)
              (when (stringp k)
                (keybinds--add k "(ghostel passthrough)" "ghostel-keymap-exceptions" file line))))))
       ;; (bind-key KEY CMD)
       ((and (eq head 'bind-key) (>= (length form) 3))
        (keybinds--add (keybinds--literal (nth 1 form)) (keybinds--cmd (nth 2 form))
                       "global" file line))
       ;; (use-package NAME ... :bind ...)
       ((eq head 'use-package)
        (let ((tail (nthcdr 2 form)))
          (while (and tail (cdr tail))
            (when (eq (car tail) :bind)
              (let ((spec (cadr tail)))
                (cond
                 ;; :bind ("KEY" . CMD)  or  :bind (("KEY" . CMD) ...)
                 ((and (consp spec) (stringp (car spec)))
                  (keybinds--add (car spec) (keybinds--cmd (cdr spec)) "global" file line))
                 ((consp spec)
                  (dolist (pair spec)
                    (when (and (consp pair) (stringp (car pair)))
                      (keybinds--add (car pair) (keybinds--cmd (cdr pair)) "global" file line)))))))
            (setq tail (cdr tail)))))))
    ;; recurse into subforms
    (let ((tail (cdr form)))
      (while (consp tail)
        (when (consp (car tail)) (keybinds--walk file line (car tail)))
        (setq tail (cdr tail))))))

(defun keybinds--file (file)
  (with-temp-buffer
    (insert-file-contents file)
    (emacs-lisp-mode)
    (goto-char (point-min))
    (condition-case nil
        (while t
          (forward-comment (point-max))
          (let ((line (line-number-at-pos (point)))
                (form (read (current-buffer))))
            (keybinds--walk file line form)))
      (end-of-file nil))))

(defun keybinds-run-args ()
  (setq keybinds--rows nil)
  (dolist (f command-line-args-left)
    (condition-case err
        (keybinds--file f)
      (error (message "keybinds: skipped %s: %S" f err))))
  (dolist (r (reverse keybinds--rows))
    (princ (mapconcat #'identity
                      (list (nth 0 r) (nth 1 r) (nth 2 r) (nth 3 r) (number-to-string (nth 4 r)))
                      "\t"))
    (terpri)))

(provide 'keybinds-extract)
;;; keybinds-extract.el ends here
