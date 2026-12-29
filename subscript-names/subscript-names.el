;;; subscript-names.el --- unique buffer names with subscript numbers -*- lexical-binding: t; -*-
;;
;; When two buffers want the same name, Emacs makes the second one unique by
;; appending "<2>", "<3>", ... ("bash", "bash<2>").  This module does the same
;; job with subscript digits instead: "bash", "bash₂", ..., "bash₂₂₇".
;;
;; WHY NOT JUST ADVISE EMACS
;; -------------------------
;; The "<N>" suffix comes from `generate-new-buffer-name', which is written in C.
;; `rename-buffer' (also C) calls it directly, C to C, so advice on it is never
;; seen there; only Lisp callers such as `generate-new-buffer' would pick it up.
;; Instead, callers ask this module for a free name FIRST and then rename to
;; that exact name, so `rename-buffer' never has to make it unique itself.
;;
;; Numbering follows Emacs: the first buffer gets the plain name, the next free
;; one gets ₂, then ₃ ...  Gaps are reused (when "bash₂" is killed, the next new
;; "bash" becomes "bash₂" again).  A buffer that already holds a candidate name
;; keeps it, so repeated renames to the same base never make it drift.
;;
;; Subscript digits ₀-₉ are U+2080..U+2089, consecutive, so any number works.
;;
;; No key bindings live here; bindings go in keybinds.el.

;;; Code:

(defun subscript-names-number (n)
  "Return the non-negative integer N written in subscript digits.
For example, 227 gives \"₂₂₇\"."
  (mapconcat (lambda (c) (char-to-string (+ #x2080 (- c ?0))))
             (number-to-string n) ""))

(defun subscript-names-unique (base &optional buffer)
  "Return BASE, or the first of BASE₂, BASE₃, ... that no buffer uses.
A name held by BUFFER itself counts as free, so a buffer renamed to the
same BASE again keeps the name it already has."
  (let ((n 1)
        (name base))
    (while (let ((holder (get-buffer name)))
             (and holder (not (eq holder buffer))))
      (setq n (1+ n)
            name (concat base (subscript-names-number n))))
    name))

(defun subscript-names-rename-buffer (base &optional buffer)
  "Rename BUFFER (default: the current buffer) to a free variant of BASE.
Like (rename-buffer BASE t), but a clash is resolved with a subscript
number (\"bash₂\") instead of \"<2>\".  Return the new name."
  (let ((buf (or buffer (current-buffer))))
    (with-current-buffer buf
      (rename-buffer (subscript-names-unique base buf)))))

;; ── Converting names that already carry "<N>" ────────────────────────────────
;; Code we do not own (ghostel) builds "NAME<N>" itself, either through
;; `generate-new-buffer' or by formatting "%s<%d>" directly.  These helpers turn
;; such a name into the subscript form after the fact.

(defconst subscript-names--angle-regexp "\\`\\(.+?\\)<\\([0-9]+\\)>\\'"
  "Matches a name ending in Emacs' uniquifying suffix: BASE<N>.")

(defun subscript-names-from-angle (name &optional buffer)
  "Return NAME with a trailing \"<N>\" turned into a subscript.
\"bash<2>\" gives \"bash₂\".  The number N is kept when BASE plus N in
subscript is free (or already held by BUFFER); otherwise the first free
`subscript-names-unique' variant of BASE is used.  A NAME without a
\"<N>\" suffix is returned unchanged."
  (if (not (string-match subscript-names--angle-regexp name))
      name
    (let* ((base (match-string 1 name))
           (wanted (concat base (subscript-names-number
                                 (string-to-number (match-string 2 name)))))
           (holder (get-buffer wanted)))
      (if (or (null holder) (eq holder buffer))
          wanted
        (subscript-names-unique base buffer)))))

(defun subscript-names-normalize-buffer (&optional buffer)
  "Rename BUFFER if its name ends in \"<N>\", using a subscript instead.
BUFFER defaults to the current buffer.  Return the (possibly new) name."
  (let ((buf (or buffer (current-buffer))))
    (with-current-buffer buf
      (let ((new (subscript-names-from-angle (buffer-name) buf)))
        (unless (equal new (buffer-name))
          (rename-buffer new))
        (buffer-name)))))

(provide 'subscript-names)
;;; subscript-names.el ends here
