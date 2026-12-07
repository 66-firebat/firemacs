;;; minor-mode-glyph-test.el --- Minor-mode indicator tests -*- lexical-binding: t; -*-
;;
;; Covers PLAN.md Major 5, Minor 1:
;;   * the scroll thumb is gone (no `sc--slice-icon' / `sc--line-slice-icon')
;;   * `sc--minor-mode-glyph' maps the six modes to their glyphs
;;   * priority: highest-priority active mode wins
;;   * fallback when nothing mapped is active
;;   * every glyph (and the fallback) is exactly one cell wide
;;   * all placeholders are distinct
;;   * a same-priority tie breaks alphabetically
;;   * `sc--jump-active' and the jump commands are gone
;;
;; Tests are order-independent: each one activates exactly the modes it needs
;; and restores the previous state.

;;; Code:

(require 'ert)
(require 'cl-lib)

(defconst sc-test--modes
  '(ghostel-emacs-mode ghostel-char-mode ghostel-comint-mode
    ghostel-line-mode rectangle-mark-mode)
  "The five modes Minor 5.1 maps, in priority order (highest first).
`shift-select-mode' was removed: it is on in EVERY buffer by default, so it
would have acted as a near-universal indicator instead of the fallback.")

;; The ghostel input modes are not plain minor-mode variables in ghostel: they
;; are switched through `ghostel--input-mode' and exposed as commands.  For the
;; lookup test we only need a boolean the map can read, so give the symbols a
;; variable binding when the running Emacs has not defined one.
;; The ghostel input modes are not plain minor-mode variables in ghostel: they
;; are switched through `ghostel--input-mode' and exposed as commands.  The map
;; only reads a boolean, so give each symbol a variable binding when the running
;; Emacs has not defined one (this mirrors how a real minor mode behaves).
(dolist (m sc-test--modes)
  (unless (boundp m)
    (set (make-local-variable m) nil)))

(defmacro sc-test--with-modes (modes &rest body)
  "Run BODY with only MODES (a list of symbols) active.
Every mapped mode is first switched off, then MODES are switched on, so the
test never inherits modes left on by the surrounding session."
  (declare (indent 1))
  `(let ((sc-test--saved (mapcar (lambda (m) (cons m (and (boundp m) (symbol-value m))))
                                 sc-test--modes)))
     (unwind-protect
         (progn
           (dolist (m sc-test--modes)
             (set (make-local-variable m) nil))
           (dolist (m ,modes)
             (unless (memq m sc-test--modes)
               (error "Test asked for %s, which is not one of the mapped modes" m))
             (set (make-local-variable m) t))
           ,@body)
       (dolist (pair sc-test--saved)
         (set (car pair) (cdr pair))
         (kill-local-variable (car pair))))))

(defun sc-test--glyph-for (mode)
  "Return the mapped glyph codepoint for MODE from the source table."
  (cddr (assq mode sc--minor-mode-icons)))

;; ── The thumb is gone ───────────────────────────────────────────────────────

(ert-deftest sc/minor-mode/thumb-functions-removed ()
  "The scroll-thumb helpers no longer exist."
  (should-not (fboundp 'sc--slice-icon))
  (should-not (fboundp 'sc--line-slice-icon)))

(ert-deftest sc/minor-mode/jump-indicator-removed ()
  "The bolt indicator, its flag and the statuscolumn jump commands are gone."
  (should-not (fboundp 'sc--jump-active))
  (should-not (boundp 'sc--jump-active))
  (should-not (fboundp 'sc-avy-goto-line))
  (should-not (fboundp 'sc-avy-goto-char-2))
  (should-not (string-match-p "󰠠" (documentation-property
                                   'sc-mode 'variable-documentation))))

;; ── The map ────────────────────────────────────────────────────────────────

(ert-deftest sc/minor-mode/map-covers-exactly-the-five-modes ()
  "The map names exactly the five agreed modes, nothing else."
  (should (equal (mapcar #'car sc--minor-mode-icons) sc-test--modes)))

(ert-deftest sc/minor-mode/all-glyphs-distinct ()
  "The mode glyphs are mutually distinct.
A mode MAY deliberately reuse the fallback codepoint (ghostel-emacs-mode does,
so it reads as the same pen-square icon), so the fallback is not required to be
unique -- only the per-mode glyphs are."
  (let ((glyphs (mapcar (lambda (entry) (cddr entry)) sc--minor-mode-icons)))
    (should (= (length glyphs) 5))
    (should (= (length (delete-dups (copy-sequence glyphs))) 5))))

(ert-deftest sc/minor-mode/all-glyphs-single-cell ()
  "Every glyph is exactly one cell wide, so the 7-cell prefix stays aligned."
  (dolist (entry sc--minor-mode-icons)
    (should (= (string-width (string (cddr entry))) 1)))
  (should (= (string-width (string sc--minor-mode-fallback)) 1)))

(ert-deftest sc/minor-mode/glyphs-are-integers-not-pasted-characters ()
  "Every entry must be an integer codepoint, never a pasted glyph or symbol.
Pasting a Nerd Font character into the source makes Lisp read it as a SYMBOL,
which `(string ...)' rejects with `wrong-type-argument characterp'.  Fail loudly
so that mistake can never reach a live session."
  (let ((glyphs (append (mapcar (lambda (entry) (cddr entry)) sc--minor-mode-icons)
                        (list sc--minor-mode-fallback))))
    (dolist (glyph glyphs)
      ;; `characterp' is true for any integer in char range, so it cannot
      ;; distinguish a real codepoint from a pasted literal.  `integerp' plus
      ;; the "not a symbol" check is what actually catches the paste mistake.
      (should (integerp glyph))
      (should-not (symbolp glyph)))))

(ert-deftest sc/minor-mode/ghostel-input-modes-drive-the-glyph ()
  "Ghostel's input modes are read from `ghostel--input-mode', not minor-mode flags.
ghostel-char-mode/emacs-mode/line-mode are COMMANDS, not boolean variables, so a
plain `(boundp ...)' check can never see them.  The map must consult
`ghostel--input-mode' so switching modes actually changes the indicator."
  (sc-test--with-modes nil
    ;; `ghostel--input-mode' is a defvar-local, read through `boundp'/`symbol-value',
    ;; so it must be set buffer-locally rather than lexically let-bound.
    (set (make-local-variable 'ghostel--input-mode) 'semi-char)
    (should (equal (sc--minor-mode-glyph) (string sc--minor-mode-fallback)))
    (dolist (pair '((char . ghostel-char-mode)
                    (emacs . ghostel-emacs-mode)
                    (line . ghostel-line-mode)))
      (set (make-local-variable 'ghostel--input-mode) (car pair))
      (should (equal (sc--minor-mode-glyph)
                     (string (cddr (assq (cdr pair) sc--minor-mode-icons))))))))

(ert-deftest sc/minor-mode/ghostel-emacs-outranks-other-ghostel-modes ()
  "Within the ghostel family, emacs mode has the highest priority."
  (sc-test--with-modes '(rectangle-mark-mode)
    (set (make-local-variable 'ghostel--input-mode) 'emacs)
    (should (equal (sc--minor-mode-glyph)
                   (string (cddr (assq 'ghostel-emacs-mode sc--minor-mode-icons)))))))

(ert-deftest sc/minor-mode/every-active-mode-produces-a-glyph ()
  "Each mapped mode, active alone, yields a string without signalling.
This is the runtime contract the integer check protects."
  (dolist (mode sc-test--modes)
    (sc-test--with-modes (list mode)
      (let ((glyph (sc--minor-mode-glyph)))
        (should (stringp glyph))
        (should (= (string-width glyph) 1))))))

(ert-deftest sc/minor-mode/placeholder-codepoints ()
  "The glyphs are integer codepoints in the Nerd Font private use area."
  (dolist (entry sc--minor-mode-icons)
    (should (integerp (cddr entry)))
    (should (>= (cddr entry) #xE000))
    (should (<= (cddr entry) #x10FFFF)))
  (should (integerp sc--minor-mode-fallback)))

(ert-deftest sc/minor-mode/ranks-are-distinct-and-ordered ()
  "Each mapped mode carries a distinct rank, in the agreed priority order."
  (should (equal (mapcar (lambda (e) (nth 1 e)) sc--minor-mode-icons)
                 '(1 2 3 4 5)))
  (should (equal (mapcar #'car sc--minor-mode-icons) sc-test--modes)))

;; ── The lookup function ────────────────────────────────────────────────────

(ert-deftest sc/minor-mode/single-mode-returns-its-glyph ()
  "With exactly one mapped mode active, its own glyph is returned."
  (dolist (mode sc-test--modes)
    (sc-test--with-modes (list mode)
      (should (equal (sc--minor-mode-glyph) (string (sc-test--glyph-for mode)))))))

(ert-deftest sc/minor-mode/no-modes-returns-fallback ()
  "With no mapped mode active, the fallback glyph is returned."
  (sc-test--with-modes nil
    (should (equal (sc--minor-mode-glyph) (string sc--minor-mode-fallback)))))

(ert-deftest sc/minor-mode/unmapped-mode-returns-fallback ()
  "An active mode that is not in the map falls back."
  (sc-test--with-modes nil
    (let ((overwrite-mode t))          ; real minor mode, not in the map
      (should overwrite-mode)
      (should (equal (sc--minor-mode-glyph) (string sc--minor-mode-fallback))))))

(ert-deftest sc/minor-mode/highest-priority-wins ()
  "When several mapped modes are active, the highest-priority one wins."
  ;; All six at once -> ghostel-emacs-mode (rank 1 of the map).
  (sc-test--with-modes sc-test--modes
    (should (equal (sc--minor-mode-glyph) (string (sc-test--glyph-for 'ghostel-emacs-mode)))))
  ;; The ghostel family outranks the selection modes.
  (sc-test--with-modes '(rectangle-mark-mode ghostel-line-mode)
    (should (equal (sc--minor-mode-glyph) (string (sc-test--glyph-for 'ghostel-line-mode)))))
  ;; ghostel-emacs-mode outranks the other ghostel modes.
  (sc-test--with-modes '(ghostel-char-mode ghostel-emacs-mode)
    (should (equal (sc--minor-mode-glyph) (string (sc-test--glyph-for 'ghostel-emacs-mode)))))
  ;; ghostel-line-mode outranks rectangle-mark-mode.
  (sc-test--with-modes '(rectangle-mark-mode ghostel-line-mode)
    (should (equal (sc--minor-mode-glyph) (string (sc-test--glyph-for 'ghostel-line-mode))))))

(ert-deftest sc/minor-mode/equal-rank-tie-breaks-alphabetically ()
  "When two active modes share a rank, the alphabetically first name wins.
The shipped map has distinct positions, so this installs a synthetic map whose
entries all share position 0 to exercise the tie-break rule itself."
  (let ((sc--minor-mode-icons '((zz-mode 1 . #xF0010)
                                (aa-mode 1 . #xF0011)
                                (mm-mode 1 . #xF0012))))
    (should (eq (sc--minor-mode-rank-tiebreak '(zz-mode aa-mode)) 'aa-mode))
    (should (eq (sc--minor-mode-rank-tiebreak '(mm-mode aa-mode zz-mode)) 'aa-mode))
    (should (eq (sc--minor-mode-rank-tiebreak '(zz-mode mm-mode)) 'mm-mode)))
  ;; A single candidate is returned unchanged; no candidates yields nil.
  (should (eq (sc--minor-mode-rank-tiebreak '(ghostel-char-mode)) 'ghostel-char-mode))
  (should-not (sc--minor-mode-rank-tiebreak nil)))

;; ── The glyph reaches the prefix ───────────────────────────────────────────

(ert-deftest sc/minor-mode/current-prefix-shows-indicator ()
  "The current-line prefix contains the mapped glyph and stays 7 cells."
  (sc-test--with-modes '(ghostel-char-mode)
    (let* ((glyph (string (sc-test--glyph-for 'ghostel-char-mode)))
           (s (sc--current-str)))
      (should (string-match-p (regexp-quote glyph) s))
      (should (= (string-width s) 7)))))

(ert-deftest sc/minor-mode/current-prefix-shows-fallback ()
  "With no mapped mode active the current-line prefix shows the fallback."
  (sc-test--with-modes nil
    (let* ((glyph (string sc--minor-mode-fallback))
           (s (sc--current-str)))
      (should (string-match-p (regexp-quote glyph) s))
      (should (= (string-width s) 7)))))

(provide 'minor-mode-glyph-test)
;;; minor-mode-glyph-test.el ends here
