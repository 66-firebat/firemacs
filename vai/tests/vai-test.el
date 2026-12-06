;;; vai-test.el --- ERT tests for vai.el label generation -*- lexical-binding: t; -*-
;;
;; Expectations come from the nvim source of truth (mru.lua §3b):
;;   RANK_KEYS (19), doubles first, then fan-out in row order, skipping equal pairs.
;; Run: vai/tests/run.sh   (headless)

(require 'ert)

(defconst vai-test--dir
  (file-name-directory (or load-file-name buffer-file-name)))

(load (expand-file-name "../vai.el" vai-test--dir) nil 'nomessage)

(ert-deftest vai/keys-are-the-19-home-first-keys ()
  "vai-keys is the 19 keys in typing-ease order: home, top, bottom."
  (should (equal vai-keys
                 '("a" "s" "d" "f" "g" "j" "k" "l"
                   "w" "e" "r" "t" "y" "u" "i" "o"
                   "c" "v" "n"))))

(ert-deftest vai/label-count-is-361 ()
  "There are 19 doubles plus 342 fan-outs: 361 two-letter labels."
  (should (= (length vai-labels) 361)))

(ert-deftest vai/doubles-come-first ()
  "The first 19 labels are the doubles, in key order."
  (should (equal (seq-take vai-labels 4) '("aa" "ss" "dd" "ff")))
  (should (equal (nth 18 vai-labels) "nn")))

(ert-deftest vai/fan-out-order-matches-lua ()
  "After the doubles, the fan-out is row order and skips equal pairs (as, ad, af...)."
  (should (equal (seq-take (nthcdr 19 vai-labels) 4) '("as" "ad" "af" "ag"))))

(ert-deftest vai/last-label-matches-lua ()
  "The 361st label is nv, matching the Lua output."
  (should (equal (car (last vai-labels)) "nv")))

(ert-deftest vai/no-duplicate-labels ()
  "Every label is unique."
  (should (= (length vai-labels) (length (delete-dups (copy-sequence vai-labels))))))

(ert-deftest vai/rank-one-is-aa ()
  "Rank 1 is aa, rank 2 is ss: labels are stable per rank."
  (should (equal (vai-label-for-rank 1) "aa"))
  (should (equal (vai-label-for-rank 2) "ss")))

(ert-deftest vai/rank-is-stable ()
  "The same rank always gives the same label."
  (should (equal (vai-label-for-rank 50) (vai-label-for-rank 50))))

(ert-deftest vai/overflow-suffixes-a-number ()
  "Past 361 the label cycles and gets a numeric suffix (aa2 for the 2nd cycle)."
  (should (equal (vai-label-for-rank 362) "aa1"))
  (should (equal (vai-label-for-rank 723) "aa2")))

(ert-deftest vai/invalid-rank-is-question-mark ()
  "A nil or non-positive rank gives ?."
  (should (equal (vai-label-for-rank nil) "?"))
  (should (equal (vai-label-for-rank 0) "?")))

;; The full sequence, compared to a fixture generated from the nvim Lua source.
;; This catches any off-by-one in the fan-out, not only the sampled positions.
(ert-deftest vai/all-labels-match-lua-fixture ()
  "All 361 labels equal the Lua generator's output, in order."
  (let* ((fixture (expand-file-name "fixtures-lua-labels.txt" vai-test--dir))
         (expected (with-temp-buffer
                     (insert-file-contents fixture)
                     (split-string (buffer-string) "\n" t))))
    (should (equal vai-labels expected))))

(provide 'vai-test)
;;; vai-test.el ends here
