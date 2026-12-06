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
            ((symbol-function 'my/ct--user) (lambda () "firebat")))
    (with-temp-buffer
      (let ((text (substring-no-properties (my/ct--tab-text (current-buffer) 1))))
        (should (equal text "aa  bash:firebat"))))))

(ert-deftest tabline/tab-text-without-label-has-no-leading-gap ()
  "With labels off the tab text still reads `bash:firebat', no leading double space."
  (cl-letf (((symbol-function 'buffer-jumper-label) (lambda (_r) ""))
            ((symbol-function 'my/ct--process-name) (lambda (_b) "bash"))
            ((symbol-function 'my/ct--user) (lambda () "firebat")))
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
            ((symbol-function 'my/ct--user) (lambda () "firebat")))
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

(ert-deftest tabline/header-line-is-spec-bar-only ()
  "The header line has one :eval element, the spec bar, and no old group-icon element."
  (let ((elems (default-value 'header-line-format)))
    (should-not (cl-some (lambda (e) (and (consp e) (eq (car e) :eval)
                                         (equal (cadr e) '(my/ct--eval-group-icon))))
                         elems))
    (should (cl-some (lambda (e) (and (consp e) (eq (car e) :eval)
                                      (equal (cadr e) '(my/ct--eval-tabbar))))
                     elems))))

(provide 'tabline-render-test)
;;; tabline-render-test.el ends here
