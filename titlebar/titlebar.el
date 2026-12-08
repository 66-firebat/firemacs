;;; titlebar.el --- window title for terminal frames (OSC 2) -*- lexical-binding: t; -*-
;;
;; Emacs sets window titles from `frame-title-format' only for GUI frames; for
;; TTY frames it never emits a title escape sequence, so a terminal emulator
;; (Ghostty) keeps its own default title ("Ghostty").  That is why the title got
;; poorer once Emacs was run as a server and attached with `emacsclient -nw'.
;;
;; This plugin makes the title real for terminal frames by writing the standard
;; OSC 2 sequence directly to the terminal:
;;
;;     ESC ] 2 ; TITLE BEL
;;
;; The title is "BUFFER-NAME : DEFAULT-DIRECTORY".
;;
;; Ghostty honours OSC 2 unless its `title' option is set (it is not), so this
;; is all that is needed.  No key bindings live here; bindings go in keybinds.el.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defgroup titlebar nil
  "Window title for terminal Emacs frames."
  :group 'frames)

(defcustom titlebar-separator " : "
  "String placed between the buffer name and `default-directory'."
  :type 'string)

(defun titlebar--strip-controls (string)
  "Return STRING with control characters removed.
A control character would terminate or corrupt the OSC sequence, so the title
text must never contain ESC or BEL."
  (replace-regexp-in-string "[[:cntrl:]]" "" (or string "")))

(defun titlebar--format ()
  "Return the window title for the current buffer.
The title is the buffer name, `titlebar-separator', and `default-directory'."
  (concat (titlebar--strip-controls (buffer-name))
          titlebar-separator
          (titlebar--strip-controls default-directory)))

(defun titlebar--osc-string ()
  "Return the OSC 2 sequence that sets the window title.
Form is ESC ] 2 ; TITLE BEL, as documented by Ghostty."
  (concat "\e]2;" (titlebar--format) "\a"))

(defvar titlebar--last-title nil
  "Last title sent, so unchanged titles are not re-emitted on every command.")

(defun titlebar-update (&optional force)
  "Push the current buffer's title to the terminal.
Does nothing on GUI frames, where `frame-title-format' already works.
Unless FORCE is non-nil, the sequence is only sent when the title changed,
since this runs from `post-command-hook' on every command."
  (unless (display-graphic-p)
    (let ((title (titlebar--format)))
      (when (or force (not (equal title titlebar--last-title)))
        (setq titlebar--last-title title)
        (send-string-to-terminal (titlebar--osc-string))))))

(defun titlebar--on-buffer-change (&rest _)
  "Refresh the title when the selected window's buffer changes.
Accepts arguments because `window-buffer-change-functions' and
`window-selection-change-functions' pass a FRAME."
  (when (and (boundp 'titlebar-mode) titlebar-mode)
    (titlebar-update)))

;;;###autoload
(define-minor-mode titlebar-mode
  "Keep the terminal window title in sync with the current buffer.
Sets \"BUFFER : DEFAULT-DIRECTORY\" via OSC 2 on terminal frames."
  :global t
  :lighter ""
  (if titlebar-mode
      (progn
        (add-hook 'window-buffer-change-functions #'titlebar--on-buffer-change)
        (add-hook 'window-selection-change-functions #'titlebar--on-buffer-change)
        (add-hook 'post-command-hook #'titlebar--on-buffer-change)
        (add-hook 'server-after-make-frame-hook #'titlebar-update)
        (titlebar-update))
    (remove-hook 'window-buffer-change-functions #'titlebar--on-buffer-change)
    (remove-hook 'window-selection-change-functions #'titlebar--on-buffer-change)
    (remove-hook 'post-command-hook #'titlebar--on-buffer-change)
    (remove-hook 'server-after-make-frame-hook #'titlebar-update)))

(provide 'titlebar)
;;; titlebar.el ends here
