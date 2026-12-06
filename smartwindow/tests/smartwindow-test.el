;;; smartwindow-test.el --- behaviour of smartwindow.el -*- lexical-binding: t; -*-
;;
;; Run via smartwindow/tests/run.sh.  Each test sets up its own window layout and
;; restores nothing global (it works inside a fresh frame-less batch session).

(require 'ert)

(defconst smartwindow-test--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory))))
  "The smartwindow/ directory.")

(load (expand-file-name "smartwindow.el" smartwindow-test--root) nil 'nomessage)

(defmacro smartwindow-test--with-one-window (&rest body)
  "Run BODY with exactly one window showing a scratch buffer."
  (declare (indent 0))
  `(with-temp-buffer
     (delete-other-windows)
     (switch-to-buffer (current-buffer))
     (should (= (length (window-list)) 1))
     ,@body))

(ert-deftest smartwindow/other-window-splits-when-alone ()
  "With one window, other-window splits right and moves to the new window."
  (smartwindow-test--with-one-window
    (smart-other-window)
    (should (= (length (window-list)) 2))))

(ert-deftest smartwindow/other-window-shows-alternate-buffer ()
  "The split window shows the alternate (most recently viewed) buffer."
  (let ((first (generate-new-buffer "sw-first"))
        (second (generate-new-buffer "sw-second")))
    (unwind-protect
        (progn
          (delete-other-windows)
          (switch-to-buffer first)
          (switch-to-buffer second)
          (smart-other-window)
          (should (eq (window-buffer (selected-window)) first)))
      (kill-buffer first)
      (kill-buffer second))))

(ert-deftest smartwindow/other-window-cycles-when-split ()
  "With two or more windows, other-window moves to another window, no new split."
  (smartwindow-test--with-one-window
    (split-window-right)
    (let ((before (selected-window)))
      (smart-other-window)
      (should (= (length (window-list)) 2))
      (should-not (eq (selected-window) before)))))

(ert-deftest smartwindow/close-window-deletes-when-split ()
  "With two windows, close-window removes the current window."
  (smartwindow-test--with-one-window
    (split-window-right)
    (smart-close-window)
    (should (= (length (window-list)) 1))))

(ert-deftest smartwindow/close-window-keeps-last-window ()
  "With one window, close-window does nothing and keeps the window."
  (smartwindow-test--with-one-window
    (let ((win (selected-window)))
      (smart-close-window)
      (should (= (length (window-list)) 1))
      (should (eq (selected-window) win)))))

(provide 'smartwindow-test)
;;; smartwindow-test.el ends here
