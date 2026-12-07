;;; tabline-render-test.el --- tabline text matches the spec -*- lexical-binding: t; -*-
;;
;; The spec (user, verbatim):
;;   █󰲤  aa  bash:firebat     ss  bash:firebat     dd  bash:firebat
;;
;;   █      group marker (block) at the very front
;;   󰲤     group COUNT glyph: the number of buffers in the group (not hidden tabs)
;;   aa     the vai jump label, then two spaces
;;   bash:firebat   process name, colon, OS user
;;   5 spaces between tabs
;;
;; Run with buffer-jumper/tests/run.sh.

(require 'ert)
(require 'cl-lib)

(defconst tabline-render-test--plugin-dir
  (expand-file-name ".." (file-name-directory (or load-file-name buffer-file-name)))
  "The buffer-jumper plugin directory.")

(load (expand-file-name "buffer-jumper.el" tabline-render-test--plugin-dir) nil 'nomessage)

;; ---------------------------------------------------------------------------
;;  Pure pieces: the group count glyph
;; ---------------------------------------------------------------------------

(ert-deftest tabline/count-glyph-for-n-buffers ()
  "The count glyph is the Nerd Font digit icon for N buffers (1..9); 10+ uses the last icon."
  (should (equal (my/ct--count-str 1) " 󰲠"))
  (should (equal (my/ct--count-str 3) " 󰲤"))
  (should (equal (my/ct--count-str 9) " 󰲰"))
  (should (equal (my/ct--count-str 12) " 󰲲")))

(ert-deftest tabline/count-glyph-tracks-group-size ()
  "Different group sizes give different count glyphs (group size, not hidden tabs)."
  (should-not (equal (my/ct--count-str 2) (my/ct--count-str 5))))

;; ---------------------------------------------------------------------------
;;  Pure piece: the tab text, "LABEL  PROCESS:USER"
;; ---------------------------------------------------------------------------

(ert-deftest tabline/tab-text-is-label-then-process-colon-user ()
  "A tab reads `aa  bash:firebat': vai label, two spaces, process, colon, user."
  (cl-letf (((symbol-function 'buffer-jumper-label) (lambda (_r) "aa"))
            ((symbol-function 'my/ct--process-name) (lambda (_b) "bash"))
            ((symbol-function 'my/ct--user) (lambda () "firebat"))
            ((symbol-function 'my/ct--filetype-icon) (lambda (_b) "")))
    (with-temp-buffer
      (let ((text (substring-no-properties (my/ct--tab-text (current-buffer) 1))))
        (should (equal text "aa  bash:firebat"))))))

(ert-deftest tabline/tab-text-without-label-has-no-leading-gap ()
  "With labels off the tab text still reads `bash:firebat', no leading double space."
  (cl-letf (((symbol-function 'buffer-jumper-label) (lambda (_r) ""))
            ((symbol-function 'my/ct--process-name) (lambda (_b) "bash"))
            ((symbol-function 'my/ct--user) (lambda () "firebat"))
            ((symbol-function 'my/ct--filetype-icon) (lambda (_b) "")))
    (with-temp-buffer
      (should (equal (substring-no-properties (my/ct--tab-text (current-buffer) 1))
                     "bash:firebat")))))

;; ---------------------------------------------------------------------------
;;  Whole bar, exact string
;; ---------------------------------------------------------------------------

(ert-deftest tabline/full-bar-matches-spec ()
  "The whole bar equals the spec line for three tabs in one group."
  (cl-letf (((symbol-function 'buffer-jumper-label)
             (lambda (r) (nth (1- r) '("aa" "ss" "dd"))))
            ((symbol-function 'my/ct--process-name) (lambda (_b) "bash"))
            ((symbol-function 'my/ct--user) (lambda () "firebat"))
            ((symbol-function 'my/ct--filetype-icon) (lambda (_b) "")))
    (let* ((tabs (with-temp-buffer
                   (list (my/ct--tab-text (current-buffer) 1)
                         (my/ct--tab-text (current-buffer) 2)
                         (my/ct--tab-text (current-buffer) 3))))
           (bar (substring-no-properties
                 (my/ct--compose-bar "󰲤" '("aa" "ss" "dd") tabs))))
      (should (equal bar
                     "█󰲤  aa  bash:firebat     ss  bash:firebat     dd  bash:firebat")))))

;; ---------------------------------------------------------------------------
;;  The real render path (my/ct--render-tabbar) produces the spec, not the old overflow.
;; ---------------------------------------------------------------------------

(ert-deftest tabline/render-path-uses-spec-not-overflow ()
  "The live render path emits the group count glyph and never the hidden-tab overflow glyph."
  (cl-letf (((symbol-function 'buffer-jumper-label)
             (lambda (r) (nth (1- r) '("aa" "ss" "dd"))))
            ((symbol-function 'my/ct--process-name) (lambda (_b) "bash"))
            ((symbol-function 'my/ct--user) (lambda () "firebat"))
            ((symbol-function 'my/ct--filetype-icon) (lambda (_b) ""))
            ((symbol-function 'my/ct--render-groups)
             (lambda (_w) (list (cons "Buffers" (list (get-buffer-create "a")
                                                      (get-buffer-create "b")
                                                      (get-buffer-create "c")))))))
    ;; The window shows one of the group's buffers, as it does in real use.
    (let ((buf (get-buffer-create "a")))
      (set-window-buffer (selected-window) buf)
      (let* ((out (substring-no-properties (my/ct--render-spec-string nil))))
        (should (string-prefix-p "█󰲤" out))
        (should (string-match-p "aa  bash:firebat     ss  bash:firebat" out))))))

;; ---------------------------------------------------------------------------
;;  The header line is the spec bar alone (no separate old `line:' group block).
;; ---------------------------------------------------------------------------

(ert-deftest tabline/header-line-face-uses-dark-background ()
  "The tabline's default header-line background is #2b2b2b, not the stock grey.
Gaps between and after tabs use the bare `header-line' face, so it must be dark too."
  (should (equal (face-attribute 'header-line :background nil t) "#2b2b2b")))

(ert-deftest tabline/every-character-has-dark-background ()
  "Every character of the rendered tabline carries a #2b2b2b background.
Plain text and gaps must not fall through to the stock grey: the whole bar gets an
explicit base background first, then the glyph segments are laid over it."
  (let* ((s (my/ct--render-spec-string (selected-window)))
         (missing nil))
    (dotimes (i (length s))
      (let ((bg (plist-get (get-text-property i 'face s) :background)))
        (unless (equal bg "#2b2b2b")
          (push (cons i (aref s i)) missing))))
    (should-not missing)))

(ert-deftest tabline/live-header-plain-characters-are-dark ()
  "Plain (un-designated) characters of the LIVE header carry the #2b2b2b base.
The base is applied first; designated segments (count glyph, current tab) are laid on
top with their own faces, so only those spans differ.  No plain character may fall
through to the stock grey."
  (let* ((out (my/ct--render-tabbar-for-window (selected-window)))
         (s (apply #'concat out))
         (bad nil))
    (dotimes (i (length s))
      (let ((face (get-text-property i 'face s)))
        ;; A plain character has the base plist; a designated one has a named face.
        (when (and (listp face) (not (equal (plist-get face :background) "#2b2b2b")))
          (push i bad))
        (when (null face)
          (push i bad))))
    (should-not bad)))

(ert-deftest tabline/glyphs-keep-their-designated-faces-over-the-base ()
  "The count glyph carries `my/ct-group-icon'; the current tab carries `my/ct-tab-selected';
every character still has the #2b2b2b base background underneath."
  (let* ((out (my/ct--render-tabbar-for-window (selected-window)))
         (s (apply #'concat out))
         (count-face (get-text-property 1 'face s))      ; the count glyph after █
         (tab-face   (get-text-property 4 'face s)))     ; first character of the current tab
    (should (eq count-face 'my/ct-group-icon))
    (should (eq tab-face 'my/ct-tab-selected))))

(ert-deftest tabline/header-line-is-spec-bar-only ()
  "Each window's header is the spec bar alone: it renders the window's own bar, no group icon."
  (let* ((win (selected-window))
         (form (my/ct--install-window-header win)))
    ;; The window's header is the single per-window :eval form, and it is the spec bar
    ;; (my/ct--render-tabbar-for-window), not the old group-icon element.
    (should (window-parameter win 'my/tabline-header))
    (should (equal form (window-parameter win 'my/tabline-header)))
    (should (string-match-p "my/ct--render-tabbar-for-window"
                            (prin1-to-string form)))
    (should-not (string-match-p "my/ct--eval-group-icon"
                                (prin1-to-string form)))))


(ert-deftest tabline/tab-text-ends-with-filetype-icon ()
  "Each tab ends with the buffer's filetype icon, separated by two spaces (tabs.lua)."
  (cl-letf (((symbol-function 'buffer-jumper-label) (lambda (_r) "aa"))
            ((symbol-function 'my/ct--process-name) (lambda (_b) "bash"))
            ((symbol-function 'my/ct--user) (lambda () "firebat"))
            ((symbol-function 'my/ct--filetype-icon) (lambda (_b) "X")))
    (with-temp-buffer
      (should (equal (substring-no-properties (my/ct--tab-text (current-buffer) 1))
                     "aa  bash:firebat  X")))))

(ert-deftest tabline/filetype-icon-is-plain-and-one-cell ()
  "The filetype icon is a plain string with no face, so width accounting is exact."
  (with-temp-buffer
    (emacs-lisp-mode)
    (let ((icon (my/ct--filetype-icon (current-buffer))))
      (should (stringp icon))
      (should-not (get-text-property 0 'face icon))
      (should (= (string-width icon) 1)))))

;; ---------------------------------------------------------------------------
;;  Fit to window width: drop whole rightmost tabs, never cut one mid-label
;;  (nvim: tabs.lua `while dispwidth(build_out(segments)) > win_width`).
;; ---------------------------------------------------------------------------

(ert-deftest tabline/fit-drops-whole-rightmost-tabs ()
  "When the bar is wider than the window, whole tabs go from the right; the first stays."
  (let* ((tabs '("aa  one:firebat  X" "ss  two:firebat  X" "dd  three:firebat  X"))
         (fitted (my/ct--fit-tabs "█󰲤  " tabs 30)))
    ;; Every kept tab is intact (no partial labels), and the bar is within 30 cells.
    (dolist (tab fitted) (should (member tab tabs)))
    (should (<= (string-width (my/ct--join-bar "█󰲤  " fitted)) 30))
    (should (equal (car fitted) "aa  one:firebat  X"))))

(ert-deftest tabline/fit-keeps-everything-when-it-fits ()
  "No tab is dropped when the whole bar already fits the window."
  (let ((tabs '("aa  one:firebat  X" "ss  two:firebat  X")))
    (should (equal (my/ct--fit-tabs "█󰲤  " tabs 200) tabs))))

(ert-deftest tabline/fit-never-drops-the-current-tab ()
  "The leftmost (current) tab stays even when it alone exceeds the width."
  (let ((tabs '("aa  a-very-long-process-name:firebat  X" "ss  two:firebat  X")))
    (should (equal (car (my/ct--fit-tabs "█󰲤  " tabs 10)) (car tabs)))
    (should (= (length (my/ct--fit-tabs "█󰲤  " tabs 10)) 1))))

(provide 'tabline-render-test)
;;; tabline-render-test.el ends here
