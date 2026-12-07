;;; prefix-width-test.el --- 7-cell gutter layout -*- lexical-binding: t; -*-
;;
;; Gutter layout (7 cells):
;;
;;   no bookmark : pad(2) + slot(1)       + gap(1) + sep(2) = 7
;;   bookmark    : pad(1) + bookmark(1) + gap(1) + slot(1) + gap(1) + sep(2) = 7
;;
;; The bookmark glyph is always separated from the label/indicator by a space;
;; when a bookmark is present the leading pad shrinks from 2 cells to 1 so the
;; total stays 7.

;;; Code:

(require 'ert)

(defconst sc-test--bookmark-glyph "\xf0c0"
  "A stand-in bookmark glyph (1 cell) for prefix tests.")

(ert-deftest sc/prefix/current-is-seven-cells ()
  "The current-line prefix is 7 cells with and without a bookmark."
  (should (= (string-width (sc--current-str)) 7))
  (should (= (string-width (sc--current-str sc-test--bookmark-glyph)) 7)))

(ert-deftest sc/prefix/label-is-seven-cells ()
  "The label prefix is 7 cells with and without a bookmark."
  (should (= (string-width (sc--lab-str "a ")) 7))
  (should (= (string-width (sc--lab-str "a " sc-test--bookmark-glyph)) 7))
  (should (= (string-width (sc--lab-str "zz")) 7)))

(ert-deftest sc/prefix/wrap-prefixes-are-seven-cells ()
  "Both wrap prefixes are 7 cells."
  (should (= (string-width (sc--sep-str)) 7))
  (should (= (string-width (sc--bump-str)) 7)))

(ert-deftest sc/prefix/space-follows-bookmark ()
  "A bookmark glyph is always followed by exactly one space.
This is the arrangement the gutter must show: ` 󰸕  ┣', never ` 󰸕┣'."
  (dolist (str (list (sc--current-str sc-test--bookmark-glyph)
                     (sc--lab-str "a " sc-test--bookmark-glyph)))
    (let ((s (substring-no-properties str)))
      ;; Find the bookmark cell, then assert the next cell is a space.
      (let ((i (cl-position (aref sc-test--bookmark-glyph 0) s)))
        (should i)
        (should (equal (aref s (1+ i)) ?\s))))))

(ert-deftest sc/prefix/no-bookmark-keeps-two-cell-pad ()
  "Without a bookmark the prefix starts with two pad cells + a blank slot.
Cells 0-2 are spaces; the occupied slot (indicator or label) is at cell 3."
  (dolist (str (list (sc--current-str) (sc--lab-str "a ")))
    (let ((s (substring-no-properties str)))
      (should (equal (substring s 0 2) "  "))
      (should (equal (aref s 2) ?\s)))))

(provide 'prefix-width-test)
;;; prefix-width-test.el ends here
