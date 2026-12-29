;;; subscript-names-test.el --- subscript buffer-name tests -*- lexical-binding: t; -*-
;;
;; Run: subscript-names/tests/run.sh   (headless)

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'subscript-names)

(defmacro subscript-names-test--with-buffers (names &rest body)
  "Create a buffer for each of NAMES, run BODY, then kill them all."
  (declare (indent 1))
  `(let ((bufs (mapcar #'get-buffer-create ,names)))
     (unwind-protect (progn ,@body)
       (mapc #'kill-buffer bufs))))

(ert-deftest subscript-names/number-digits ()
  "Every digit maps to its subscript, for numbers of any length."
  (should (equal (subscript-names-number 2) "₂"))
  (should (equal (subscript-names-number 10) "₁₀"))
  (should (equal (subscript-names-number 227) "₂₂₇"))
  (should (equal (subscript-names-number 1234567890) "₁₂₃₄₅₆₇₈₉₀")))

(ert-deftest subscript-names/free-base-is-used-as-is ()
  "With no clash the name is unchanged."
  (should (equal (subscript-names-unique "sn-test-free") "sn-test-free")))

(ert-deftest subscript-names/clash-gets-subscript-two ()
  "The first clash gets ₂, like Emacs' <2>."
  (subscript-names-test--with-buffers '("sn-test")
    (should (equal (subscript-names-unique "sn-test") "sn-test₂"))))

(ert-deftest subscript-names/large-numbers ()
  "Numbering keeps going past one digit: the 227th buffer is BASE₂₂₇."
  (let ((names (cons "sn-big"
                     (cl-loop for n from 2 to 226
                              collect (concat "sn-big" (subscript-names-number n))))))
    (subscript-names-test--with-buffers names
      (should (equal (subscript-names-unique "sn-big") "sn-big₂₂₇")))))

(ert-deftest subscript-names/gaps-are-reused ()
  "When BASE₂ is gone but BASE₃ exists, the next one is BASE₂."
  (subscript-names-test--with-buffers '("sn-gap" "sn-gap₃")
    (should (equal (subscript-names-unique "sn-gap") "sn-gap₂"))))

(ert-deftest subscript-names/buffer-keeps-its-own-name ()
  "Renaming a buffer to the base it already uses does not move it."
  (subscript-names-test--with-buffers '("sn-own")
    (let ((second (generate-new-buffer "tmp")))
      (unwind-protect
          (progn
            (subscript-names-rename-buffer "sn-own" second)
            (should (equal (buffer-name second) "sn-own₂"))
            ;; Same request again: stays ₂, does not become ₃.
            (subscript-names-rename-buffer "sn-own" second)
            (should (equal (buffer-name second) "sn-own₂")))
        (kill-buffer second)))))

(ert-deftest subscript-names/rename-takes-plain-name-when-freed ()
  "Once the plain name is free again, a rename takes it."
  (let ((first (get-buffer-create "sn-free"))
        (second (generate-new-buffer "tmp")))
    (unwind-protect
        (progn
          (subscript-names-rename-buffer "sn-free" second)
          (should (equal (buffer-name second) "sn-free₂"))
          (kill-buffer first)
          (subscript-names-rename-buffer "sn-free" second)
          (should (equal (buffer-name second) "sn-free")))
      (when (buffer-live-p first) (kill-buffer first))
      (kill-buffer second))))

(ert-deftest subscript-names/rename-defaults-to-current-buffer ()
  "With no BUFFER argument the current buffer is renamed, and the name returned."
  (subscript-names-test--with-buffers '("sn-cur")
    (with-temp-buffer
      (should (equal (subscript-names-rename-buffer "sn-cur") "sn-cur₂"))
      (should (equal (buffer-name) "sn-cur₂")))))

;; ── Converting "<N>" names ──

(ert-deftest subscript-names/from-angle-keeps-the-number ()
  "\"NAME<N>\" becomes NAME plus N in subscript, multi-digit too."
  (should (equal (subscript-names-from-angle "sn-a<2>") "sn-a₂"))
  (should (equal (subscript-names-from-angle "*ghostel*<227>") "*ghostel*₂₂₇")))

(ert-deftest subscript-names/from-angle-leaves-other-names-alone ()
  "Names without a trailing <N> are unchanged."
  (should (equal (subscript-names-from-angle "plain") "plain"))
  (should (equal (subscript-names-from-angle "a<b>") "a<b>"))
  (should (equal (subscript-names-from-angle "x<2>y") "x<2>y")))

(ert-deftest subscript-names/from-angle-falls-back-when-taken ()
  "If BASE with subscript N is taken, the first free variant is used."
  (subscript-names-test--with-buffers '("sn-fb" "sn-fb₂")
    (should (equal (subscript-names-from-angle "sn-fb<2>") "sn-fb₃"))))

(ert-deftest subscript-names/normalize-renames-generated-buffer ()
  "A buffer that `generate-new-buffer' named NAME<2> is renamed to NAME₂."
  (subscript-names-test--with-buffers '("sn-gen")
    (let ((b (generate-new-buffer "sn-gen")))
      (unwind-protect
          (progn
            (should (equal (buffer-name b) "sn-gen<2>"))
            (should (equal (subscript-names-normalize-buffer b) "sn-gen₂"))
            (should (equal (buffer-name b) "sn-gen₂")))
        (kill-buffer b)))))

;;; subscript-names-test.el ends here
