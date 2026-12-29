;;; broot.el --- broot file manager in a ghostel terminal -*- lexical-binding: t; -*-
;;
;; A broot session is a ghostel terminal running broot, as a buffer you can open
;; and close.  `my/broot-default-directory' toggles one: outside a session it opens
;; a session rooted at `default-directory'; inside one it closes it, cd-ing the
;; terminal it came from to broot's current directory.
;;
;; This plugin defines functions and a mode only.  Key bindings live in keybinds.el.

(require 'ghostel nil t)

(defvar my/broot-buffer-prefix "broot"
  "Buffer-name prefix for broot session buffers (uniquified, so several can exist).")

(defvar-local my/broot-source-buffer nil
  "The buffer this broot session was opened from.
Set after `broot-mode' is established, because `define-derived-mode' wipes
buffer-local variables.")

(define-derived-mode broot-mode ghostel-mode "Broot"
  "Major mode for a broot session: a ghostel terminal whose process is broot.
Derived from `ghostel-mode' so `derived-mode-p' tells a session from a plain
terminal.  Set before the process is spawned, since ghostel refuses mode changes
on a live terminal.")

;; ── Opening ──────────────────────────────────────────────────────

(defun my/broot--open (dir)
  "Open a broot session rooted at DIR in the current window.  Return its buffer."
  (require 'ghostel nil t)
  (let* ((source-buf (current-buffer))
         (broot-exe (executable-find "broot"))
         (dir (file-name-as-directory (expand-file-name dir))))
    (unless broot-exe
      (user-error "broot: binary not found on `exec-path'"))
    (unless (fboundp 'ghostel-exec)
      (user-error "broot: `ghostel-exec' unavailable; ghostel is not installed"))
    (let ((buf (generate-new-buffer my/broot-buffer-prefix)))
      (condition-case err
          (progn
            (with-current-buffer buf
              (setq default-directory dir)
              (broot-mode)
              (setq my/broot-source-buffer source-buf))
            (pop-to-buffer buf (append display-buffer--same-window-action
                                       '((category . comint))))
            (ghostel-exec buf broot-exe nil)
            (message "broot: %s" dir)
            buf)
        ((error quit)
         (when (buffer-live-p buf) (kill-buffer buf))
         (signal (car err) (cdr err)))))))

;; ── Reading broot's directory ────────────────────────────────────

(defun my/broot-current-directory (&optional buffer)
  "Return the directory broot is rooted at, for BUFFER (default: current).
Read from the broot process's /proc/<pid>/cwd, which broot keeps synced to the
focused panel.  Return nil silently when BUFFER is not a broot session."
  (let* ((buf (or buffer (current-buffer)))
         (in-broot (and (buffer-live-p buf)
                        (with-current-buffer buf (derived-mode-p 'broot-mode))))
         (pid (and in-broot (buffer-local-value 'ghostel--pid buf)))
         (proc-cwd (and pid (format "/proc/%s/cwd" pid)))
         (dir (and proc-cwd (file-exists-p proc-cwd) (file-symlink-p proc-cwd))))
    (cond
     (dir (file-name-as-directory dir))
     (in-broot
      (message "broot: cannot read the directory of this session (pid %s)" pid)
      nil))))

(defun my/broot-sync-default-directory (&optional buffer)
  "Set BUFFER's `default-directory' from the live broot process; return it, or nil."
  (let ((buf (or buffer (current-buffer))))
    (when-let* ((dir (my/broot-current-directory buf)))
      (with-current-buffer buf (setq-local default-directory dir))
      dir)))

;; ── Closing ──────────────────────────────────────────────────────

(defun my/broot--cd-source-on-close (broot-buf)
  "Close BROOT-BUF, putting the user in the terminal it came from at broot's directory.
If the source is a live plain ghostel terminal, send it `cd <dir>' and switch to
it.  Otherwise just close the session."
  (let* ((dir (my/broot-sync-default-directory broot-buf))
         (src (and (buffer-live-p broot-buf)
                   (buffer-local-value 'my/broot-source-buffer broot-buf)))
         (src-terminal
          (and src (buffer-live-p src)
               (with-current-buffer src
                 (and (derived-mode-p 'ghostel-mode)
                      (not (derived-mode-p 'broot-mode))
                      (bound-and-true-p ghostel--process)
                      (process-live-p ghostel--process))))))
    (when src-terminal
      (when dir
        (with-current-buffer src
          (ghostel-send-string (format "cd %s && clear\n"
                                       (shell-quote-argument dir)))))
      (switch-to-buffer src))
    (when (buffer-live-p broot-buf)
      (kill-buffer broot-buf))))

;; ── Toggle ───────────────────────────────────────────────────────

(defun my/broot-default-directory ()
  "Toggle a broot session.  Inside one, close it (cd-ing the source terminal).
Outside one, open a session rooted at `default-directory'."
  (interactive)
  (if (derived-mode-p 'broot-mode)
      (my/broot--cd-source-on-close (current-buffer))
    (my/broot--open default-directory)))

(provide 'broot)
;;; broot.el ends here
