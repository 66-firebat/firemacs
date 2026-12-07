;;; encircle-test.el --- ERT tests for vai's squared (encircled) letter glyphs -*- lexical-binding: t; -*-
;;
;; Source of truth: nvim lua/config/statuscolumn.lua
;;   encircle(ch) -> nr2char(0xF0B08 + (byte - 97)) for a-z, else unchanged.
;;   MDI "alpha-<letter>-box": a = U+F0B08, z = U+F0B21.
;;   Only lowercase letters are squared; spaces and punctuation pass through.
;;
;; Run: vai/tests/run.sh   (headless)

(require 'ert)

(defconst vai-encircle-test--dir
  (file-name-directory (or load-file-name buffer-file-name)))

(load (expand-file-name "../vai.el" vai-encircle-test--dir) nil 'nomessage)

(defconst vai-encircle-test--base #xF0B08
  "Codepoint of MDI alpha-a-box; each following letter is one higher.")

(ert-deftest vai/encircle-a-is-the-base-codepoint ()
  "Bare a maps to U+F0B08, the first boxed letter."
  (should (= (aref (vai-encircle-char "a") 0) vai-encircle-test--base)))

(ert-deftest vai/encircle-z-is-the-last-codepoint ()
  "Bare z maps to U+F0B21 (base + 25), as the nvim range ends there."
  (should (= (aref (vai-encircle-char "z") 0) (+ vai-encircle-test--base 25))))

(ert-deftest vai/encircle-every-letter-follows-the-stride ()
  "a-z map to consecutive codepoints from the base, matching encircle()."
  (dotimes (i 26)
    (should (= (aref (vai-encircle-char (string (+ ?a i))) 0)
               (+ vai-encircle-test--base i)))))

(ert-deftest vai/encircle-leaves-non-letters-alone ()
  "Spaces, punctuation, digits and uppercase pass through unchanged."
  (dolist (s '(" " "." "," "/" "~" "@" "1" "A" "Z" "-"))
    (should (equal (vai-encircle-char s) s))))

(ert-deftest vai/encircle-string-squares-only-lowercase ()
  "A string squares each lowercase letter and leaves the rest intact."
  (should (equal (vai-encircle-string "a ") (concat (vai-encircle-char "a") " ")))
  (should (equal (vai-encircle-string "1/") "1/")))

(ert-deftest vai/encircle-string-is-one-cell-per-letter ()
  "Each squared glyph is exactly 1 display cell, so a label keeps its width."
  (dotimes (i 26)
    (let ((glyph (vai-encircle-char (string (+ ?a i)))))
      (should (= (string-width glyph) 1)))))

(ert-deftest vai/encircle-handles-empty-string ()
  "The empty string stays empty."
  (should (equal (vai-encircle-string "") "")))

(provide 'encircle-test)
;;; encircle-test.el ends here
