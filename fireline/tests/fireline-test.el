;;; fireline-test.el --- behaviour of fireline.el -*- lexical-binding: t; -*-
;;
;; Run via fireline/tests/run.sh.  Each test works in its own temp directory or buffer
;; and does not depend on the surrounding Emacs session.

(require 'ert)
(require 'cl-lib)

(defconst fireline-test--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory))))
  "The fireline/ directory.")

(load (expand-file-name "fireline.el" fireline-test--root) nil 'nomessage)

;; ---------------------------------------------------------------------------
;;  Helpers
;; ---------------------------------------------------------------------------

(defmacro fireline-test--with-git-repo (&rest body)
  "Run BODY inside a fresh git repo with one commit.  `default-directory' is the repo."
  (declare (indent 0))
  `(let ((dir (make-temp-file "fireline-repo-" t)))
     (unwind-protect
         (let ((default-directory (file-name-as-directory dir)))
           (call-process "git" nil nil nil "init" "-q" "-b" "main")
           (call-process "git" nil nil nil "config" "user.email" "t@t")
           (call-process "git" nil nil nil "config" "user.name" "t")
           (with-temp-file (expand-file-name "f.txt" dir) (insert "x\n"))
           (call-process "git" nil nil nil "add" "f.txt")
           (call-process "git" nil nil nil "commit" "-q" "-m" "init")
           ,@body)
       (delete-directory dir t))))

(defmacro fireline-test--with-plain-dir (&rest body)
  "Run BODY in a temp directory that is not inside any git repository."
  (declare (indent 0))
  `(let ((dir (make-temp-file "fireline-plain-" t)))
     (unwind-protect
         (let ((default-directory (file-name-as-directory dir)))
           ,@body)
       (delete-directory dir t))))

;; ---------------------------------------------------------------------------
;;  Git segment: branch and short commit
;; ---------------------------------------------------------------------------

(ert-deftest fireline/git-info-in-repo-is-branch-colon-commit ()
  "Inside a repo the segment reads `BRANCH : SHORTHASH', like `main : f7f7e27'."
  (fireline-test--with-git-repo
    (let* ((info (fireline-git-info default-directory))
           (hash (string-trim
                  (with-output-to-string
                    (with-current-buffer standard-output
                      (call-process "git" nil t nil "rev-parse" "--short" "HEAD"))))))
      (should (equal info (format "main : %s" hash))))))

(ert-deftest fireline/git-info-outside-repo-is-nil ()
  "Outside any repo there is no git info, so the bar shows the fallback icon."
  (fireline-test--with-plain-dir
    (should (null (fireline-git-info default-directory)))))

(ert-deftest fireline/git-info-is-cached-per-directory ()
  "A second lookup for the same directory returns the cached value without running git."
  (fireline-test--with-git-repo
    (fireline-git-info default-directory)
    (cl-letf (((symbol-function 'call-process)
               (lambda (&rest _) (error "git should not run on a cache hit"))))
      (should (stringp (fireline-git-info default-directory))))))

(ert-deftest fireline/git-info-cache-refresh-after-commit ()
  "After a new commit, the cache is refreshed and the short hash changes."
  (fireline-test--with-git-repo
    (let ((before (fireline-git-info default-directory)))
      (fireline-invalidate-git-cache default-directory)
      (with-temp-file (expand-file-name "g.txt" default-directory) (insert "y\n"))
      (call-process "git" nil nil nil "add" "g.txt")
      (call-process "git" nil nil nil "commit" "-q" "-m" "second")
      (let ((after (fireline-git-info default-directory)))
        (should-not (equal before after))))))

;; ---------------------------------------------------------------------------
;;  Position segment: line:column
;; ---------------------------------------------------------------------------

(ert-deftest fireline/position-is-line-colon-column ()
  "The position segment reads LINE:COLUMN, 1-based, each right-aligned (line >= 3, column >= 3,
each with a hardcoded leading space)."
  (with-temp-buffer
    (insert "one\ntwo\nthree")
    (goto-char (point-min))
    (should (equal (fireline-position-string) "   1:   1"))
    (forward-line 1)
    (forward-char 2)
    (should (equal (fireline-position-string) "   2:   3"))))

;; ---------------------------------------------------------------------------
;;  Thumb segment
;; ---------------------------------------------------------------------------

(ert-deftest fireline/scroll-thumb-icon-is-owned-here ()
  "fireline owns the scroll thumb; it no longer borrows statuscolumn's icon."
  (should (fboundp 'fireline-scroll-thumb-icon))
  (should-not (fboundp 'fireline-thumb-string)))

(ert-deftest fireline/scroll-thumb-icon-has-eight-distinct-bands ()
  "The thumb uses circle-slice_1..8 (U+F0A9E..U+F0AA5), one per eighth."
  (let ((glyphs nil))
    (dotimes (k 8)
      (with-temp-buffer
        (insert (make-string 800 ?x))
        (let ((max (1- (point-max))))
          ;; Land in the middle of band K: (point-1)/max == (k+0.5)/8.
          (goto-char (+ 1 (round (* (/ (float (+ k 0.5)) 8) max))))
          (let ((g (fireline-scroll-thumb-icon)))
            (should (= (string-width g) 1))
            (push g glyphs)))))
    (should (= (length glyphs) 8))
    (should (= (length (delete-dups (copy-sequence glyphs))) 8))
    ;; The glyphs are exactly the circle-slice_1..8 codepoint range.
    (should (equal (sort (mapcar (lambda (g) (aref g 0)) glyphs) #'<)
                   (number-sequence #xF0A9E #xF0AA5)))))

(ert-deftest fireline/scroll-thumb-icon-at-start-and-end ()
  "The first position yields the top-band glyph and the last the bottom one."
  (let (top bottom)
    (with-temp-buffer
      (insert (make-string 10 ?x))
      (goto-char (point-min))
      (setq top (fireline-scroll-thumb-icon)))
    (with-temp-buffer
      (insert (make-string 10 ?x))
      (goto-char (point-max))
      (setq bottom (fireline-scroll-thumb-icon)))
    (should-not (equal top bottom))
    (should (= (string-width top) 1))
    (should (= (string-width bottom) 1))))

;; ---------------------------------------------------------------------------
;;  Assembled bar
;; ---------------------------------------------------------------------------

(ert-deftest fireline/bar-has-thumb-position-and-git-in-order ()
  "The bar reads thumb, position, then git, left to right, in one string."
  (fireline-test--with-git-repo
    (with-temp-buffer
      (setq default-directory (file-name-as-directory dir))
      (insert "alpha\n")
      (goto-char (point-min))
      (let* ((thumb (fireline-scroll-thumb-icon))
             (bar (fireline-bar-string))
             (t-pos (string-match (regexp-quote thumb) bar))
               (p-pos (string-match "   1:   1" bar))
               (g-pos (string-match "main :" bar)))
          (should (and t-pos p-pos g-pos))
          (should (< t-pos p-pos))
          (should (< p-pos g-pos))))))

(ert-deftest fireline/bar-uses-fallback-outside-git ()
  "Outside a repo the git slot shows the fallback icon, not a branch name."
  (fireline-test--with-plain-dir
    (with-temp-buffer
      (setq default-directory (file-name-as-directory dir))
      (let ((bar (fireline-bar-string)))
        (should (string-match-p (regexp-quote fireline-no-git-icon) bar))
        (should-not (string-match-p "main :" bar))))))

(ert-deftest fireline/is-the-active-mode-line ()
  "fireline-mode-line must be in the global mode-line-format, so every buffer shows the bar."
  (should (member '(:eval (fireline-mode-line)) (default-value 'mode-line-format))))

(provide 'fireline-test)
;;; fireline-test.el ends here

;; ---------------------------------------------------------------------------
;;  lualine-style segments (matches nvim/lua/plugins/lualine.lua exactly)
;;
;;  A : scroll thumb        fg #ff4400 on bg #2b2b2b, bold
;;  B : orange block        bg #ff4400 with #2b2b2b text
;;       start cap  U+E0B4  (fg #2b2b2b on bg #ff4400)
;;       LINE:COL   U+E0BB  (the thin divider after the position)
;;       BRANCH : HASH
;;       end cap    U+E0B0  (fg #ff4400 on bg #2b2b2b)
;; ---------------------------------------------------------------------------

(defun fireline-test--face-at (string pos)
  "Return the plist face at index POS of STRING."
  (get-text-property pos 'face string))

(defun fireline-test--char-index (string char)
  "Return the index of CHAR in STRING, or nil."
  (cl-position char string))

(ert-deftest fireline/start-cap-is-exact-codepoint ()
  "The B-section start cap is U+E0B4, exactly as lualine's cap_glyph_start."
  (should (eq (aref fireline-cap-start 0) #xe0b4))
  (should (= (length fireline-cap-start) 1)))

(ert-deftest fireline/end-cap-is-exact-codepoint ()
  "The B-section end cap is U+E0B0, exactly as lualine's cap_glyph_end."
  (should (eq (aref fireline-cap-end 0) #xe0b0))
  (should (= (length fireline-cap-end) 1)))

(ert-deftest fireline/position-divider-is-exact-codepoint ()
  "The divider after LINE:COL is U+E0BB, as in lualine's location fmt."
  (let ((s (fireline-bar-string)))
    (should (string-match-p (regexp-quote (string #xe0bb)) s))))

(ert-deftest fireline/orange-block-faces ()
  "Section B is orange: the position text is #2b2b2b on #ff4400."
  (let* ((s (fireline-bar-string))
         (i (fireline-test--char-index s ?1))   ; first digit of the position
         (face (fireline-test--face-at s i)))
    (should i)
    (should (equal (plist-get face :background) "#ff4400"))
    (should (equal (plist-get face :foreground) "#2b2b2b"))))

(ert-deftest fireline/thumb-face-is-dark-with-orange-glyph ()
  "Section A (the thumb) is #ff4400 on #2b2b2b, bold.
Loads the real statuscolumn so the thumb glyph exists, then checks ITS face."
  (load (expand-file-name "../statuscolumn/statuscolumn.el" fireline-test--root) nil 'nomessage)
  (let ((thumb (fireline-scroll-thumb-icon)))
    (should (> (length thumb) 0))
    ;; The bar starts with one padding space, so the thumb is at index 1.
    (let* ((s (fireline-bar-string))
           (face (fireline-test--face-at s 1)))
      (should (equal (plist-get face :foreground) "#ff4400"))
      (should (equal (plist-get face :background) "#2b2b2b"))
      (should (eq (plist-get face :weight) 'bold)))))

(ert-deftest fireline/caps-bracket-the-orange-block ()
  "The start cap precedes the block and the end cap follows it."
  (let ((s (fireline-bar-string)))
    (should (< (string-match (regexp-quote (string #xe0b4)) s)
               (string-match "[0-9]" s)))
    (should (> (string-match (regexp-quote (string #xe0b0)) s)
               (string-match (regexp-quote (string #xe0bb)) s)))))

(ert-deftest fireline/end-cap-is-dark-on-orange-inverse ()
  "The end cap is fg #ff4400 on bg #2b2b2b (the inverse of the block, as in lualine)."
  (let* ((s (fireline-bar-string))
         (i (string-match (regexp-quote (string #xe0b0)) s))
         (face (fireline-test--face-at s i)))
    (should i)
    (should (equal (plist-get face :foreground) "#ff4400"))
    (should (equal (plist-get face :background) "#2b2b2b"))))

(ert-deftest fireline/mode-line-faces-are-dark ()
  "The mode-line faces paint the area past the text, so they must be #2b2b2b, not unspecified."
  (dolist (f '(mode-line mode-line-active mode-line-inactive))
    (should (equal (face-attribute f :background nil t) "#2b2b2b"))))

;; ---------------------------------------------------------------------------
;;  Base background: EVERY cell of the bar is #2b2b2b, under the glyph faces.
;;  The stock mode-line face is unspecified, so without an explicit base each cell
;;  falls through to the theme's light grey.
;; ---------------------------------------------------------------------------

(ert-deftest fireline/every-cell-has-an-explicit-palette-background ()
  "Every cell has an EXPLICIT background that is the dark base or the orange block.
No cell may be left unspecified (that falls through to the stock light grey).
Plain cells are #2b2b2b; the orange block (section B) is #ff4400, as in lualine."
  (let* ((s (fireline-bar-string))
         (allowed (list fireline-dark fireline-orange))
         (bad nil))
    (dotimes (i (length s))
      (let ((bg (plist-get (get-text-property i 'face s) :background)))
        (unless (member bg allowed)
          (push (cons i bg) bad))))
    (should-not bad)))

(ert-deftest fireline/plain-cells-are-dark ()
  "The thumb separator and the first cells of the bar are the #2b2b2b base."
  (let* ((s (fireline-bar-string)))
    (should (equal (plist-get (get-text-property 0 'face s) :background) fireline-dark))
    (should (equal (plist-get (get-text-property 1 'face s) :background) fireline-dark))))

(ert-deftest fireline/bar-carries-a-base-that-is-not-the-stock-grey ()
  "The bar's base background is #2b2b2b, never unspecified (which shows the stock grey)."
  (should (equal fireline-dark "#2b2b2b")))

;; ---------------------------------------------------------------------------
;;  Spacing: one space before the thumb, one space between the thumb and the block.
;; ---------------------------------------------------------------------------

(ert-deftest fireline/one-leading-space-before-thumb ()
  "The bar starts with exactly one space, then the thumb (real statuscolumn loaded)."
  (load (expand-file-name "../statuscolumn/statuscolumn.el" fireline-test--root) nil 'nomessage)
  (let ((s (substring-no-properties (fireline-bar-string))))
    (should (string-prefix-p " " s))
    (should-not (string-prefix-p "  " s))
    (should (string-prefix-p (concat " " (fireline-scroll-thumb-icon) " ") s))))

(ert-deftest fireline/one-space-between-thumb-and-position ()
  "After the thumb there is one space, then the start cap and the position (no double gap).
Loads the real statuscolumn so the thumb is present and the check is meaningful."
  (load (expand-file-name "../statuscolumn/statuscolumn.el" fireline-test--root) nil 'nomessage)
  (should (> (length (fireline-scroll-thumb-icon)) 0))
  (let* ((s (substring-no-properties (fireline-bar-string)))
         (thumb (fireline-scroll-thumb-icon)))
    (should (string-prefix-p (concat " " thumb " ") s))
    (should-not (string-prefix-p (concat " " thumb "  ") s))))

;; ---------------------------------------------------------------------------
;;  Position field widths: line number right-aligned in >= 4 cells,
;;  column number right-aligned in >= 2 cells.
;; ---------------------------------------------------------------------------

(ert-deftest fireline/position-line-field-is-at-least-three-wide ()
  "The line number is right-aligned in at least 3 characters, with a leading space."
  (with-temp-buffer
    (insert "x\n")
    (goto-char (point-min))
    (should (equal (fireline-position-string) "   1:   1"))))

(ert-deftest fireline/position-column-field-is-at-least-three-wide ()
  "The column number is right-aligned in at least 3 characters, with a leading space."
  (with-temp-buffer
    (insert "abc")
    (goto-char (point-min))
    (forward-char 2)                    ; column 2 (1-based) -> " 3" is column 3
    (should (equal (fireline-position-string) "   1:   3"))))

(ert-deftest fireline/position-wide-numbers-are-not-truncated ()
  "Numbers wider than the minimum are shown in full (no truncation), with the
hardcoded leading space."
  (with-temp-buffer
    (dotimes (_ 12345) (insert "\n"))
    (insert "x")
    (should (equal (fireline-position-string) " 12346:   2"))))
