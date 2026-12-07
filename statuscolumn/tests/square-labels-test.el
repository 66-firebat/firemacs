;;; square-labels-test.el --- ERT tests for squared letter labels in the gutter -*- lexical-binding: t; -*-
;;
;; Labels are squared for DISPLAY only (vai-encircle-*), exactly as the nvim
;; statuscolumn does with `encircle'.  Jump matching must keep using raw ASCII.
;; Run: statuscolumn/tests/run.sh   (headless)

(require 'ert)
(require 'cl-lib)

(defconst sc-square-test--dir
  (file-name-directory (or load-file-name buffer-file-name)))

(load (expand-file-name "../statuscolumn.el" sc-square-test--dir) nil 'nomessage)
(require 'vai)

(ert-deftest sc/label-a-renders-as-a-squared-glyph ()
  "The label for the first visible line is the squared glyph for `a'."
  (let ((s (sc--lab-str "a ")))
    (should (string-match-p (regexp-quote (vai-encircle-char "a")) s))
    ;; The raw ASCII letter must NOT survive in the rendered prefix.
    (should-not (string-match-p "a" s))))

(ert-deftest sc/label-z-renders-as-its-own-glyph ()
  "z renders as the z glyph, not as a or any other letter."
  (let ((s (sc--lab-str "z ")))
    (should (string-match-p (regexp-quote (vai-encircle-char "z")) s))
    (should-not (string-match-p (regexp-quote (vai-encircle-char "a")) s))))

(ert-deftest sc/label-prefix-stays-eight-cells-wide ()
  "Squaring the label does not change the prefix width: still 8 cells, so
the separator aligns on every row.  Width is measured in display cells, not
bytes, because a glyph is 1 cell but several bytes."
  (dolist (raw '("a " "z " "m " ". " "1 "))
    (should (= (string-width (sc--lab-str raw)) 8))))

(ert-deftest sc/label-punctuation-is-not-squared ()
  "Punctuation labels pass through unchanged; only letters are squared."
  (let ((s (sc--lab-str ". ")))
    (should (string-match-p (regexp-quote ".") s))))

(ert-deftest sc/jump-pairs-keep-raw-ascii ()
  "sc--pairs holds raw ASCII labels so key matching is unaffected by display
squaring.  Typing `a' must still match the line labelled `a'."
  (with-temp-buffer
    (insert "one\ntwo\nthree\n")
    (goto-char (point-min))
    (set-window-buffer (selected-window) (current-buffer))
    (sc--init)
    (let ((labels (mapcar (lambda (p) (string-trim (car p))) sc--pairs)))
      (should (equal labels '("a" "b" "c"))))))

(ert-deftest sc/current-line-prefix-is-unaffected ()
  "The current line shows the slice icon and bump, with no label glyph."
  (let ((s (sc--current-str)))
    (should-not (string-match-p (regexp-quote (vai-encircle-char "a")) s))
    (should (= (string-width s) 8))))

(provide 'square-labels-test)
;;; square-labels-test.el ends here
