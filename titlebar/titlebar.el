;;; titlebar.el --- window title for GUI and terminal frames -*- lexical-binding: t; -*-
;;
;; The title is "BUFFER-NAME : DEFAULT-DIRECTORY" on every kind of frame.
;;
;; GUI frames: Emacs titles them from `frame-title-format' (and
;; `icon-title-format' when iconified).  The default is
;; "BUFFER - GNU Emacs at HOST", so `titlebar-mode' sets both formats to the
;; same "BUFFER : DIRECTORY" layout, and restores the old values when turned off.
;;
;; Terminal frames: by default Emacs sends no title escape sequence to a TTY
;; (the built-in `xterm-set-window-title' option, Emacs 27+, is off and only
;; covers xterm-type terminals), so a terminal emulator (Ghostty) keeps its own
;; default title ("Ghostty").  For those frames this plugin writes the standard
;; OSC 2 sequence directly to the terminal:
;;
;;     ESC ] 2 ; TITLE BEL
;;
;; Ghostty honours OSC 2 unless its `title' option is set (it is not), so this
;; is all that is needed.  No key bindings live here; bindings go in keybinds.el.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defgroup titlebar nil
  "Window title for GUI and terminal Emacs frames."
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

(defvar titlebar-frame-title-format
  '("%b" titlebar-separator default-directory)
  "Mode-line construct used as the GUI frame title while `titlebar-mode' is on.
\"%b\" is the buffer name.  The two symbols are shown as their values, so a
\"%\" in the directory name is printed literally, not treated as a format.")

(defvar titlebar--saved-title-formats nil
  "The (FRAME-TITLE-FORMAT . ICON-TITLE-FORMAT) in effect before the mode was on.")

(defvar titlebar--last-title nil
  "Last title sent, so unchanged titles are not re-emitted on every command.")

(defun titlebar-update (&optional force)
  "Push the current buffer's title to the terminal.
Does nothing on GUI frames, which are titled by `frame-title-format'
\(see `titlebar-mode').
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
  "Keep the window title in sync with the current buffer.
Shows \"BUFFER : DEFAULT-DIRECTORY\": via `frame-title-format' on GUI
frames, and via OSC 2 on terminal frames."
  :global t
  :lighter ""
  (if titlebar-mode
      (progn
        (unless titlebar--saved-title-formats
          (setq titlebar--saved-title-formats
                (cons frame-title-format icon-title-format)))
        (setq frame-title-format titlebar-frame-title-format
              icon-title-format titlebar-frame-title-format)
        (add-hook 'window-buffer-change-functions #'titlebar--on-buffer-change)
        (add-hook 'window-selection-change-functions #'titlebar--on-buffer-change)
        (add-hook 'post-command-hook #'titlebar--on-buffer-change)
        (add-hook 'server-after-make-frame-hook #'titlebar-update)
        (titlebar-update))
    (when titlebar--saved-title-formats
      (setq frame-title-format (car titlebar--saved-title-formats)
            icon-title-format (cdr titlebar--saved-title-formats)
            titlebar--saved-title-formats nil))
    (remove-hook 'window-buffer-change-functions #'titlebar--on-buffer-change)
    (remove-hook 'window-selection-change-functions #'titlebar--on-buffer-change)
    (remove-hook 'post-command-hook #'titlebar--on-buffer-change)
    (remove-hook 'server-after-make-frame-hook #'titlebar-update)))

(provide 'titlebar)
;;; titlebar.el ends here
