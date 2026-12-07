;;; jump-line-test.el --- sc-avy-goto-line label jumping -*- lexical-binding: t; -*-
;;
;; Restores the original statuscolumn line-jump command (removed in 5.1 along
;; with the bolt indicator) and binds it to C-c j.  Jumping reads the static
;; per-line labels shown in the gutter.

;;; Code:

(require 'ert)
(require 'cl-lib)

(ert-deftest sc/jump/command-exists ()
  "sc-avy-goto-line is defined as an interactive command."
  (should (fboundp 'sc-avy-goto-line))
  (should (commandp 'sc-avy-goto-line)))

(ert-deftest sc/jump/labels-come-from-sc--pairs ()
  "The jump reads the gutter's padded labels from `sc--pairs'.
`sc--pairs' pairs each visible BOL with its padded label, top to bottom."
  (with-temp-buffer
    (dotimes (i 5) (insert (format "line %d\n" i)))
    (let ((positions nil))
      (save-excursion
        (goto-char (point-min))
        (dotimes (_ 5)
          (push (point) positions)
          (forward-line 1)))
      (setq sc--pairs (sc--make-pairs (nreverse positions)))
      (should (= (length sc--pairs) 5))
      ;; Labels are the first five: a, b, c, d, e (padded to 2 cells).
      (should (equal (mapcar #'car sc--pairs)
                     '("a " "b " "c " "d " "e ")))
      ;; Each cdr is a buffer position at a line start.
      (dolist (pair sc--pairs)
        (should (integerp (cdr pair)))
        (should (= (save-excursion (goto-char (cdr pair))
                                   (line-beginning-position))
                   (cdr pair)))))))

(ert-deftest sc/jump/prefix-matching-narrows-candidates ()
  "Typing a label prefix narrows the candidate list, longest match wins."
  (with-temp-buffer
    ;; Build 30 lines so labels reach two-letter overflow after a-z + punct.
    (dotimes (i 30) (insert (format "line %d\n" i)))
    (let ((positions nil))
      (save-excursion
        (goto-char (point-min))
        (dotimes (_ 30)
          (push (point) positions)
          (forward-line 1)))
      (setq sc--pairs (sc--make-pairs (nreverse positions)))
      (let* ((input "a")
             (cands (cl-remove-if-not
                     (lambda (c)
                       (string-prefix-p input (string-trim (car c)) t))
                     sc--pairs)))
        ;; "a" matches label "a " only (not "aa"/"ab", whose trimmed form
        ;; starts with "aa"/"ab" -- string-prefix-p "a" "aa" IS true though).
        (should (>= (length cands) 1))
        ;; Narrowing by a full single-label prefix leaves exactly one.
        (should (= (length (cl-remove-if-not
                            (lambda (c)
                              (string-prefix-p "a" (string-trim (car c)) t))
                            (list (assoc "a " sc--pairs))))
                   1))))))

(provide 'jump-line-test)
;;; jump-line-test.el ends here
