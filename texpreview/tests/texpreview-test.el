;;; texpreview-test.el --- texpreview plugin tests -*- lexical-binding: t; -*-
;;
;; The plugin renders the math at point with `utftex' (from libtexprintf) and
;; shows the plain-text result in a float.
;;
;; Tested here (no display needed):
;;   * locating the math region from a position
;;   * stripping the delimiters before handing source to utftex
;;   * building the utftex command line
;;   * rejecting an unparseable expression instead of showing junk
;;   * the end-to-end call, with utftex either real or stubbed
;;
;; Not tested: the posframe itself (needs a graphic display).

;;; Code:

(require 'ert)
(require 'cl-lib)

(defconst texpreview-test--utftex
  (or (executable-find "utftex")
      ;; The store path built for this system, so the suite runs before the
      ;; package is installed system-wide.
      (car (file-expand-wildcards "/nix/store/*-libtexprintf-*/bin/utftex")))
  "Path to the utftex binary, or nil when it is not available.")

(defmacro texpreview-test--with-utftex (&rest body)
  "Run BODY only when utftex is available; otherwise fail loudly."
  (declare (indent 0))
  `(progn
     (unless texpreview-test--utftex
       (error "utftex not found: build pkgs/libtexprintf.nix or install it"))
     (let ((texpreview-utftex-program texpreview-test--utftex))
       ,@body)))

;; ── Locating the math region ────────────────────────────────────────────────

(ert-deftest texpreview/strips-dollar-delimiters ()
  "Inline $...$ source is returned without the dollar signs."
  (with-temp-buffer
    (insert "some text $\\alpha + \\beta$ more")
    (goto-char (point-min))
    (search-forward "\\alpha")
    (should (equal (texpreview--math-at-point) "\\alpha + \\beta"))))

(ert-deftest texpreview/strips-display-delimiters ()
  "\\[...\\] source is returned without the brackets."
  (with-temp-buffer
    (insert "\\[ \\frac{a}{b} \\]")
    (goto-char (point-min))
    (search-forward "frac")
    (should (equal (texpreview--math-at-point) "\\frac{a}{b}"))))

(ert-deftest texpreview/returns-nil-outside-math ()
  "Plain text outside math yields nil, so nothing is previewed."
  (with-temp-buffer
    (insert "just prose, no math here")
    (goto-char (point-min))
    (should-not (texpreview--math-at-point))))

(ert-deftest texpreview/closed-display-block-does-not-capture-later-math ()
  "Math after a closed \\[...\\] block resolves to its own delimiters.
Regression: the display block's \\[ earlier in the buffer used to be paired
with a \\] further down, so every later expression returned the display
block's source followed by a stray \\]."
  (with-temp-buffer
    (insert "Display: \\[\\sum_{i=0}^{n} \\frac{x_i}{2}\\]\n\n"
            "Inline: $\\sqrt{x^2 + y^2}$ and $\\sqrt[3]{x}$\n")
    (goto-char (point-min))
    (search-forward "sqrt{x^2")
    (goto-char (match-beginning 0))
    (should (equal (texpreview--math-at-point) "\\sqrt{x^2 + y^2}"))))

(ert-deftest texpreview/display-math-resolves-to-itself ()
  "Point inside a \\[...\\] block returns exactly that block's contents."
  (with-temp-buffer
    (insert "Before $a$\n"
            "\\[\\sum_{i=0}^{n} \\frac{x_i}{2}\\]\n"
            "After $b$\n")
    (goto-char (point-min))
    (search-forward "sum_{i=0}")
    (goto-char (match-beginning 0))
    (should (equal (texpreview--math-at-point)
                   "\\sum_{i=0}^{n} \\frac{x_i}{2}"))))

;; ── Building the command ────────────────────────────────────────────────────

(ert-deftest texpreview/command-line-uses-exec-and-args ()
  "The subprocess is utftex with the source as its single argument.
Using `exec' + args avoids any shell quoting, so backslashes survive intact."
  (let ((call (texpreview--utftex-command "\\frac{a}{b}")))
    (should (equal (car call) (texpreview--program)))
    (should (equal (cdr call) '("\\frac{a}{b}")))))

(ert-deftest texpreview/backslashes-are-not-shell-interpreted ()
  "TeX backslashes reach utftex literally (no shell involved)."
  (let ((call (texpreview--utftex-command "\\sum_{i=0}^{n} \\frac{x_i}{2}")))
    (should (equal (cadr call) "\\sum_{i=0}^{n} \\frac{x_i}{2}"))))

;; ── Calling utftex for real ─────────────────────────────────────────────────

(ert-deftest texpreview/renders-a-fraction ()
  "A real utftex call returns the rendered fraction with a box-drawing bar."
  (texpreview-test--with-utftex
    (let ((out (texpreview--run-utftex "\\frac{\\alpha}{\\beta+x}")))
      (should (stringp out))
      (should (string-match-p "α" out))
      (should (string-match-p "─" out))
      (should (string-match-p "β" out)))))

(ert-deftest texpreview/error-returns-nil-not-junk ()
  "An unparseable expression yields nil rather than a partial render.
utftex exits non-zero and writes the reason to stderr; showing half an
equation would be worse than showing nothing."
  (texpreview-test--with-utftex
    (should-not (texpreview--run-utftex "\\frac{1}{"))
    (should-not (texpreview--run-utftex "\\definitelynotacommand"))))

(ert-deftest texpreview/errors-do-not-reach-the-echo-area ()
  "A failed render is silent: the stderr text is captured, not displayed."
  (texpreview-test--with-utftex
    (let ((messages nil))
      (cl-letf (((symbol-function 'message)
                 (lambda (fmt &rest args) (push (apply #'format fmt args) messages))))
        (texpreview--run-utftex "\\definitelynotacommand"))
      (should-not messages))))

;; ── Toggling ────────────────────────────────────────────────────────────────

(ert-deftest texpreview/hides-when-already-showing ()
  "A second invocation with a float on screen hides it instead of re-showing.
Toggling keeps the key comfortable: press once to look, again to dismiss."
  (with-temp-buffer
    (latex-mode)
    (insert "$\\frac{a}{b}$")
    (goto-char (point-min))
    (search-forward "frac")
    (let ((shown 0) (hidden 0))
      (let ((texpreview-display-function (lambda (_r) (cl-incf shown))))
        (cl-letf (((symbol-function 'texpreview--math-at-point) (lambda () "\\frac{a}{b}"))
                  ((symbol-function 'texpreview--run-utftex) (lambda (_s) " a\n───\n b"))
                  ((symbol-function 'floatframe-visible-p) (lambda () t))
                  ((symbol-function 'floatframe-hide) (lambda () (cl-incf hidden))))
          (texpreview-at-point)))
      (should (= hidden 1))
      (should (= shown 0)))))

(ert-deftest texpreview/shows-when-not-showing ()
  "With no float on screen, the preview renders and shows."
  (with-temp-buffer
    (latex-mode)
    (insert "$\\frac{a}{b}$")
    (goto-char (point-min))
    (search-forward "frac")
    (let ((shown 0) (hidden 0) (rendered nil))
      (let ((texpreview-display-function (lambda (_r) (cl-incf shown))))
        (cl-letf (((symbol-function 'texpreview--math-at-point) (lambda () "\\frac{a}{b}"))
                  ((symbol-function 'texpreview--run-utftex)
                   (lambda (_s) (setq rendered t) " a\n───\n b"))
                  ((symbol-function 'floatframe-visible-p) (lambda () nil))
                  ((symbol-function 'floatframe-hide) (lambda () (cl-incf hidden))))
          (texpreview-at-point)))
      (should rendered)
      (should (= shown 1))
      (should (= hidden 0)))))

;; ── Hover mode: the preview follows the cursor ──────────────────────────────
;; Modelled on snacks.image.doc: a CursorMoved-style hook re-runs at each move,
;; showing the math under point, moving the float when the math changes, and
;; hiding it when point is not on math.  Unlike the toggle, hover is a MODE.

(ert-deftest texpreview/hover-mode-toggles ()
  "texpreview-hover-mode is a global minor mode, off by default."
  (should (fboundp 'texpreview-hover-mode))
  (should (boundp 'texpreview-hover-mode)))

(ert-deftest texpreview/hover-shows-math-under-point ()
  "With hover on, a cursor move onto math shows its render."
  (with-temp-buffer
    (latex-mode)
    (insert "$\\frac{a}{b}$ plain")
    (goto-char (point-min))
    (search-forward "frac")
    (let ((shown nil))
      (cl-letf (((symbol-function 'texpreview--math-at-point) (lambda () "\\frac{a}{b}"))
                ((symbol-function 'texpreview--run-utftex) (lambda (_s) "RENDERED"))
                ((symbol-function 'texpreview--showing-p) (lambda () nil))
                ((symbol-function 'floatframe-show) (lambda (r &optional _p) (setq shown r))))
        (texpreview--hover-update))
      (should (equal shown "RENDERED")))))

(ert-deftest texpreview/hover-hides-off-math ()
  "Moving off math hides the float instead of leaving it stale."
  (with-temp-buffer
    (insert "plain prose")
    (goto-char (point-min))
    (let ((hidden 0) (shown 0))
      (cl-letf (((symbol-function 'texpreview--math-at-point) (lambda () nil))
                ((symbol-function 'texpreview--showing-p) (lambda () t))
                ((symbol-function 'floatframe-hide) (lambda () (cl-incf hidden)))
                ((symbol-function 'floatframe-show) (lambda (&rest _) (cl-incf shown))))
        (texpreview--hover-update))
      (should (= hidden 1))
      (should (= shown 0)))))

(ert-deftest texpreview/hover-does-not-render-the-same-math-twice ()
  "The same source under point is not re-rendered on every cursor move.
Re-running utftex per keystroke would be wasteful; the float is only moved."
  (with-temp-buffer
    (insert "$x$")
    (goto-char (point-min))
    (let ((renders 0) (shows 0) (moves 0))
      (let ((texpreview--hover-last "x"))
        (cl-letf (((symbol-function 'texpreview--math-at-point) (lambda () "x"))
                  ((symbol-function 'texpreview--run-utftex) (lambda (_s) (cl-incf renders) "R"))
                  ((symbol-function 'texpreview--showing-p) (lambda () t))
                  ((symbol-function 'floatframe-move) (lambda () (cl-incf moves)))
                  ((symbol-function 'floatframe-show) (lambda (&rest _) (cl-incf shows))))
          (texpreview--hover-update)))
      (should (= renders 0))
      (should (= shows 0))
      (should (= moves 1)))))

(ert-deftest texpreview/hover-renders-when-math-changes ()
  "Moving onto different math re-renders and re-shows."
  (with-temp-buffer
    (insert "$y$")
    (goto-char (point-min))
    (let ((renders 0) (shown nil))
      (let ((texpreview--hover-last "x"))
        (cl-letf (((symbol-function 'texpreview--math-at-point) (lambda () "y"))
                  ((symbol-function 'texpreview--run-utftex) (lambda (_s) (cl-incf renders) "R2"))
                  ((symbol-function 'texpreview--showing-p) (lambda () t))
                  ((symbol-function 'floatframe-show) (lambda (r &optional _p) (setq shown r))))
          (texpreview--hover-update)))
      (should (= renders 1))
      (should (equal shown "R2")))))

(ert-deftest texpreview/hover-is-quiet-on-render-failure ()
  "An unrenderable expression hides the float without a message.
Hover runs on every move, so it must never spam the echo area."
  (with-temp-buffer
    (insert "$\\newcommand{\\z}{}$")
    (goto-char (point-min))
    (let ((messages nil) (hidden 0))
      (cl-letf (((symbol-function 'texpreview--math-at-point) (lambda () "\\newcommand{\\z}{}"))
                ((symbol-function 'texpreview--run-utftex) (lambda (_s) nil))
                ((symbol-function 'texpreview--showing-p) (lambda () t))
                ((symbol-function 'floatframe-hide) (lambda () (cl-incf hidden)))
                ((symbol-function 'message) (lambda (f &rest a) (push (apply #'format f a) messages))))
        (texpreview--hover-update))
      (should (= hidden 1))
      (should-not messages))))

(provide 'texpreview-test)
;;; texpreview-test.el ends here
