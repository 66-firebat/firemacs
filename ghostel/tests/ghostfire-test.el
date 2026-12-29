;;; ghostfire-test.el --- ERT tests for ghostfire terminal naming -*- lexical-binding: t; -*-
;;
;; The index lives in a buffer-local variable, not in the buffer name.  The name
;; is just the process label (for example "bash").
;; Run: ghostel/tests/run.sh   (headless)

(require 'ert)
(require 'cl-lib)

(defconst ghostfire-test--dir
  (file-name-directory (or load-file-name buffer-file-name)))

(defun ghostfire-test--load ()
  "Load ghostfire without requiring a real ghostel process."
  (load (expand-file-name "../ghostfire.el" ghostfire-test--dir) nil 'nomessage))

(defun ghostfire-test--fake-terminal (name index)
  "Make a buffer NAME that looks like a managed terminal at INDEX."
  (let ((buf (generate-new-buffer name)))
    (with-current-buffer buf
      (setq-local my/ghostel--index index))
    buf))

(ert-deftest ghostfire/index-is-not-in-the-name ()
  "A managed terminal's name is its label only: no leading number."
  (ghostfire-test--load)
  (should (equal (my/ghostel--name 3 "bash") "bash")))

(ert-deftest ghostfire/index-is-read-from-variable ()
  "The index comes from the buffer-local variable, not the name."
  (ghostfire-test--load)
  (let ((buf (ghostfire-test--fake-terminal "bash" 4)))
    (should (= (my/ghostel--buffer-index buf) 4))
    (kill-buffer buf)))

(ert-deftest ghostfire/next-available-skips-used-indexes ()
  "The lowest free index is chosen, even when the names do not encode it."
  (ghostfire-test--load)
  (let ((a (ghostfire-test--fake-terminal "bash" 1))
        (b (ghostfire-test--fake-terminal "zsh" 2)))
    (should (= (my/ghostel-next-available) 3))
    (kill-buffer a) (kill-buffer b)))

(ert-deftest ghostfire/next-available-reuses-a-gap ()
  "An index freed by killing a terminal is reused first."
  (ghostfire-test--load)
  (let ((a (ghostfire-test--fake-terminal "bash" 1))
        (b (ghostfire-test--fake-terminal "zsh" 2)))
    (kill-buffer a)
    (should (= (my/ghostel-next-available) 1))
    (kill-buffer b)))

(ert-deftest ghostfire/managed-name-uses-variable-not-prefix ()
  "A terminal is managed because it has an index, not because its name starts with a digit."
  (ghostfire-test--load)
  (let ((buf (ghostfire-test--fake-terminal "bash" 1)))
    (should (my/ghostel--managed-buffer-p buf))
    (kill-buffer buf))
  (with-temp-buffer
    (rename-buffer "1  notmanaged")
    (should-not (my/ghostel--managed-buffer-p (current-buffer)))))

(provide 'ghostfire-test)
;;; ghostfire-test.el ends here

(ert-deftest ghostfire/name-clash-uses-subscript ()
  "Two terminals running the same program are \"bash\" and \"bash₂\", not
\"bash<2>\", and relabeling to the same program does not shift the number."
  (ghostfire-test--load)
  (let ((a (ghostfire-test--fake-terminal "t1" 1))
        (b (ghostfire-test--fake-terminal "t2" 2)))
    (unwind-protect
        (progn
          (my/ghostel--apply-name a "bash")
          (my/ghostel--apply-name b "bash")
          (should (equal (buffer-name a) "bash"))
          (should (equal (buffer-name b) "bash₂"))
          (my/ghostel--apply-name b "bash")
          (should (equal (buffer-name b) "bash₂")))
      (kill-buffer a)
      (kill-buffer b))))

(ert-deftest ghostfire/ghostel-created-buffer-gets-subscript ()
  "A buffer ghostel creates as NAME<N> is renamed to NAME with subscript N."
  (ghostfire-test--load)
  (let ((a (get-buffer-create "*gf-term*"))
        (b (generate-new-buffer "*gf-term*")))
    (unwind-protect
        (progn
          (should (eq (my/ghostel--subscript-created b) b))
          (should (equal (buffer-name b) "*gf-term*₂")))
      (kill-buffer a)
      (kill-buffer b))))

(ert-deftest ghostfire/ghostel-title-rename-gets-subscript ()
  "After ghostel's title rename produces NAME<2>, the buffer becomes NAME₂
and ghostel's managed name follows, so title tracking keeps working."
  (ghostfire-test--load)
  (let ((a (get-buffer-create "gf-title"))
        (b (generate-new-buffer "tmp")))
    (unwind-protect
        (with-current-buffer b
          (defvar ghostel--managed-buffer-name)
          (setq-local ghostel--managed-buffer-name nil)
          (rename-buffer "gf-title" t)            ; what ghostel does
          (setq ghostel--managed-buffer-name (buffer-name))
          (my/ghostel--subscript-managed-rename "gf-title")
          (should (equal (buffer-name) "gf-title₂"))
          (should (equal ghostel--managed-buffer-name "gf-title₂")))
      (kill-buffer a)
      (kill-buffer b))))
