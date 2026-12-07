;;; per-window-tabline-test.el --- each window owns its tabline -*- lexical-binding: t; -*-
;;
;; Requirement (user): the MRU is one shared singleton, but every window must have its
;; OWN copy of the tabline, as in nvim's tabs.lua (one winbar per window).  A window's
;; header must be built from that window, not guessed from the selected window.
;;
;; Run with buffer-jumper/tests/run.sh.

(require 'ert)
(require 'cl-lib)

(defconst per-window-tabline-test--plugin-dir
  (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name)))
  "The buffer-jumper plugin directory.")

(load (expand-file-name "buffer-jumper.el" per-window-tabline-test--plugin-dir) nil 'nomessage)

(defmacro per-window-tabline-test--with-two-windows (w1 w2 &rest body)
  "Run BODY with W1 and W2 bound to two side-by-side windows, sole frame content."
  (declare (indent 2))
  `(let ((,w1 nil) (,w2 nil)
         ;; These tests exercise the ENABLED design, whatever the user's current setting.
         (buffer-jumper-tabline-enable t))
     (setq my/ct--mru-store nil)
     (delete-other-windows)
     (setq ,w1 (selected-window))
     (setq ,w2 (split-window-right))
     (unwind-protect (progn ,@body)
       (when (window-live-p ,w2) (delete-window ,w2)))))

;; ---------------------------------------------------------------------------
;;  Each window's header is its own, not a shared global.
;; ---------------------------------------------------------------------------

(ert-deftest per-window/header-is-window-local ()
  "Each window carries its own header-line-format, not one shared global value."
  (per-window-tabline-test--with-two-windows w1 w2
    (my/ct--install-window-header w1)
    (my/ct--install-window-header w2)
    (should (local-variable-p 'header-line-format (window-buffer w1)))
    (should (window-parameter w1 'my/tabline-header))
    (should (window-parameter w2 'my/tabline-header))
    ;; Each window gets a distinct header object (its own copy), not the same shared one.
    (should-not (eq (window-parameter w1 'my/tabline-header)
                    (window-parameter w2 'my/tabline-header)))))

(ert-deftest per-window/windows-show-their-own-buffer-as-current ()
  "With two different buffers, each window's tab bar marks ITS OWN buffer, not the other's."
  (per-window-tabline-test--with-two-windows w1 w2
    (let ((a (get-buffer-create "per-window-alpha"))
          (b (get-buffer-create "per-window-beta")))
      (set-window-buffer w1 a)
      (set-window-buffer w2 b)
      ;; Render w2 while w1 is selected: the old resolver guessed the wrong window here.
      (select-window w1)
      ;; The window's own buffer must be in its bar.  Its group is the same for both
      ;; buffers, so the other window's buffer name must not appear in this bar's
      ;; first tab (the one this window is on).
      (let* ((out2 (substring-no-properties (my/ct--render-spec-string w2)))
             (first-tab (car (split-string (substring out2 1) "     "))))
        (should (string-match-p "per-window-beta" first-tab))
        (should-not (string-match-p "per-window-alpha" first-tab))))))

(ert-deftest per-window/header-form-renders-its-own-window-not-the-selected ()
  "A window's header form is bound to THAT window, even when another window is selected.
Checked structurally: format-mode-line needs a frame, so batch cannot render it."
  (per-window-tabline-test--with-two-windows w1 w2
    (set-window-buffer w1 (get-buffer-create "per-window-gamma"))
    (set-window-buffer w2 (get-buffer-create "per-window-delta"))
    (my/ct--install-window-header w1)
    (my/ct--install-window-header w2)
    (select-window w1)
    (let ((form2 (window-parameter w2 'my/tabline-header))
          (form1 (window-parameter w1 'my/tabline-header)))
      ;; Each window's form names its own window, not the selected one.
      (should (string-match-p (regexp-quote (format "%S" w2)) (prin1-to-string form2)))
      (should (string-match-p (regexp-quote (format "%S" w1)) (prin1-to-string form1)))
      (should-not (equal form1 form2)))))

(ert-deftest per-window/mru-stays-one-shared-list ()
  "The MRU is one shared variable: windows write it, none keeps its own copy."
  (per-window-tabline-test--with-two-windows w1 w2
    (set-window-buffer w1 (get-buffer-create "per-window-shared"))
    (set-window-buffer w2 (get-buffer-create "per-window-shared"))
    (my/ct--update-all-windows)
    ;; No window carries its own MRU copy any more.
    (should-not (window-parameter w1 'my/tabline-data))
    (should-not (window-parameter w2 'my/tabline-data))
    ;; The one shared store holds the MRU, and both windows read the same data.
    (should my/ct--mru-store)
    (should (equal (plist-get (my/ct--get-data w1) :mru)
                   (plist-get (my/ct--get-data w2) :mru)))))

;; ---------------------------------------------------------------------------
;;  Each window's OWN buffer is its leftmost (aa) tab, as in tabs.lua render(winid).
;;  The global MRU is one shared list and is never reordered by a render.
;; ---------------------------------------------------------------------------

(defun per-window-tabline-test--first-tab-buffer (window)
  "Return the buffer name shown in the leftmost tab of WINDOW's bar."
  (let* ((out (substring-no-properties (my/ct--render-spec-string window)))
         (first (car (split-string (substring out 1) "     "))))
    ;; first looks like "󰲤  aa  NAME:firebat  ICON"; the name is the token before ':'.
    (when (string-match "  \\([^ :]+\\):" first)
      (match-string 1 first))))

(ert-deftest per-window/own-buffer-is-leftmost-in-each-window ()
  "Each window's first tab is that window's own buffer, even when the shared MRU head differs."
  (per-window-tabline-test--with-two-windows w1 w2
    (let ((a (get-buffer-create "per-window-one"))
          (b (get-buffer-create "per-window-two")))
      (set-window-buffer w1 a)
      (set-window-buffer w2 b)
      (my/ct--update-all-windows)
      ;; The shared MRU head is whichever buffer was touched last (b here).
      (should (equal (buffer-name (car (my/ct--mru-list))) "per-window-two"))
      (should (equal (per-window-tabline-test--first-tab-buffer w1) "per-window-one"))
      (should (equal (per-window-tabline-test--first-tab-buffer w2) "per-window-two")))))

(ert-deftest per-window/render-never-reorders-shared-mru ()
  "Rendering a window must not change the shared MRU order."
  (per-window-tabline-test--with-two-windows w1 w2
    (set-window-buffer w1 (get-buffer-create "per-window-x"))
    (set-window-buffer w2 (get-buffer-create "per-window-y"))
    (my/ct--update-all-windows)
    (let ((before (copy-sequence (my/ct--mru-list))))
      (my/ct--render-spec-string w1)
      (my/ct--render-spec-string w2)
      (should (equal before (my/ct--mru-list))))))

(ert-deftest per-window/switch-in-one-window-refreshes-the-other ()
  "Switching a buffer in one window updates the OTHER window's labels (aa->ss shift).
This is the cross-window hook: a change to the shared MRU re-renders every window."
  (per-window-tabline-test--with-two-windows w1 w2
    (let ((a (get-buffer-create "per-window-p"))
          (b (get-buffer-create "per-window-q")))
      (set-window-buffer w1 a)
      (set-window-buffer w2 b)
      (my/ct--update-all-windows)
      ;; Before: w2 shows its own buffer (q) first; p is the second tab.
      (let ((rank-p-before (my/ct--rank-of-name "per-window-p")))
        ;; Switch w1 to a new buffer, promoting it to the shared MRU head.
        (select-window w1)
        (set-window-buffer w1 (get-buffer-create "per-window-r"))
        (my/ct--run-mru-hook)
        ;; The other window (w2) must now see p's rank changed (moved down one).
        (let ((rank-p-after (my/ct--rank-of-name "per-window-p")))
          (should (equal (1+ rank-p-before) rank-p-after)))
        ;; w2 keeps ITS OWN buffer leftmost (aa), while its other tabs use the new global
        ;; ranks.  w1 switched to r, which is now the shared MRU head.
        (should (string-match-p "aa  per-window-q"
                                (substring-no-properties (my/ct--render-spec-string w2))))
        (should (equal (buffer-name (car (my/ct--mru-list))) "per-window-r"))))))

(ert-deftest per-window/every-window-redraws-on-mru-change ()
  "An MRU change forces redisplay of ALL windows, not just the selected one."
  (per-window-tabline-test--with-two-windows w1 w2
    (let ((forced nil))
      (cl-letf (((symbol-function 'force-window-update)
                 (lambda (&optional obj) (push obj forced))))
        (my/ct--run-mru-hook))
      (should (memq w1 forced))
      (should (memq w2 forced)))))

(provide 'per-window-tabline-test)
;;; per-window-tabline-test.el ends here
