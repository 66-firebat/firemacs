;;; index-label-test.el --- ERT tests for sc--index-label and label padding -*- lexical-binding: t; -*-
;;
;; Contract exercised here:
;;   - sc--index-label returns the RAW label for a 0-based visible-line index.
;;     a-z, then punctuation, then two-letter overflow (aa, ab, ... zz).
;;   - sc--label-pad returns the fixed 2-cell DISPLAY form used by the gutter.
;;     This is the single place the label width is decided.
;;     `sc--make-pairs` and `sc--lab-str` must NOT re-pad.
;;
;; Run: statuscolumn/tests/run.sh   (headless)

(require 'ert)

(defconst sc-index-test--dir
  (file-name-directory (or load-file-name buffer-file-name)))

(load (expand-file-name "../statuscolumn.el" sc-index-test--dir) nil 'nomessage)
(require 'vai)

(ert-deftest sc/raw-label-first-letters ()
  "0-25 are the bare lowercase letters."
  (should (equal (sc--index-label 0) "a"))
  (should (equal (sc--index-label 25) "z")))

(ert-deftest sc/raw-label-punctuation-follows ()
  "26 onwards is punctuation, in the declared order, with no padding."
  (should (equal (sc--index-label 26) "."))
  (should (equal (sc--index-label 27) ","))
  (should (equal (sc--index-label 51) "~")))

(ert-deftest sc/raw-label-overflow-is-two-letters ()
  "After punctuation the labels are two letters, starting aa at 52."
  (should (equal (sc--index-label 52) "aa"))
  (should (equal (sc--index-label 53) "ab"))
  (should (equal (sc--index-label 77) "az"))
  (should (equal (sc--index-label 78) "ba")))

(ert-deftest sc/raw-label-overflow-end-is-zz ()
  "The two-letter range ends at zz (index 727); 676 labels, 26*26."
  (should (equal (sc--index-label 727) "zz")))

(ert-deftest sc/raw-label-never-mixes-punctuation-into-overflow ()
  "The old scheme produced '. a' at 728 and '( m' at 1000.  Two-letter and
three-letter labels must be letters only."
  (dolist (n '(728 754 780 1000 2000 3000))
    (should (string-match-p "\\`[a-z]+\\'" (sc--index-label n)))))

(ert-deftest sc/raw-labels-are-unique ()
  "No two indices share a label across the whole two-letter range."
  (let ((seen (make-hash-table :test 'equal)) (dups 0))
    (dotimes (n 728)
      (let ((l (sc--index-label n)))
        (when (gethash l seen) (cl-incf dups))
        (puthash l n seen)))
    (should (zerop dups))))

(ert-deftest sc/padded-label-is-always-two-cells ()
  "Every padded label is exactly 2 display cells, so the separator aligns."
  (dolist (n '(0 25 26 51 52 77 727))
    (should (= (string-width (sc--label-pad (sc--index-label n))) 2))))

(ert-deftest sc/padded-label-squares-can-be-measured ()
  "Padded labels keep width 2 after squaring (a glyph is 1 cell)."
  (dolist (n '(0 25 26 52 53))
    (should (= (string-width (sc--encircle (sc--label-pad (sc--index-label n)))) 2))))

(ert-deftest sc/make-pairs-does-not-re-pad ()
  "sc--make-pairs stores the padded label verbatim: exactly 2 cells, never 3.
This is the regression guard for the old double-padding."
  (let ((pairs (sc--make-pairs (number-sequence 1 60))))
    (should (cl-every (lambda (p) (= (string-width (car p)) 2)) pairs))
    ;; Label for the first entry must be the padded form of index 0.
    (should (equal (car (car pairs)) (sc--label-pad "a")))))

(ert-deftest sc/raw-label-overflow-beyond-zz-is-three-letters ()
  "Past zz the labels become three letters, in clean base-26 order:
728=aaa, 729=aab, 1403=azz, 1404=baa.  (The old code gave 'aaaa' here.)"
  (should (equal (sc--index-label 728) "aaa"))
  (should (equal (sc--index-label 729) "aab"))
  (should (equal (sc--index-label 1403) "azz"))
  (should (equal (sc--index-label 1404) "baa")))

(ert-deftest sc/raw-labels-are-unique-across-3000-indices ()
  "No duplicates anywhere in the first 3000 labels, including the width change."
  (let ((seen (make-hash-table :test 'equal)) (dups 0))
    (dotimes (n 3000)
      (let ((l (sc--index-label n)))
        (when (gethash l seen) (cl-incf dups))
        (puthash l n seen)))
    (should (zerop dups))))

(provide 'index-label-test)
;;; index-label-test.el ends here
