;;; smartwindow.el --- smart window switching and closing -*- lexical-binding: t; -*-
;;
;; Provides the two window commands the old Alt-w / Alt-W behaviour used.  The
;; keys are NOT bound here: bindings live in keybinds.el.
;;
;;   smart-other-window  With one window, split right and show the alternate
;;                       (most recently viewed) buffer in the new window.  With
;;                       two or more windows, move to the other window.
;;   smart-close-window  Close the current window.  The last window is kept.

;;;###autoload
(defun smart-other-window ()
  "Switch to the other window.  If only one window exists, split right first.
The new window shows the alternate (most recently viewed) buffer,
falling back to the current buffer if there is none."
  (interactive)
  (if (= (length (window-list)) 1)
      (let ((alt (or (other-buffer) (current-buffer))))
        (split-window-right)
        (other-window 1)
        (switch-to-buffer alt))
    (other-window 1)))

;;;###autoload
(defun smart-close-window ()
  "Close the current window.  If it is the last window in the frame, do nothing."
  (interactive)
  (if (= (length (window-list)) 1)
      (message "Last window in frame, doing nothing")
    (delete-window)))

(provide 'smartwindow)
;;; smartwindow.el ends here
