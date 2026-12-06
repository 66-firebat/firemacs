;;; fireline.el --- custom bottom bar (modeline) -*- lexical-binding: t; -*-
;;
;; A one-line bottom bar in the lualine style:
;;
;;     󰄰  1:1  main : f7f7e27
;;
;;   thumb     the statuscolumn scroll-thumb icon (`sc--slice-icon')
;;   position  LINE:COLUMN of point
;;   git       BRANCH : SHORT-COMMIT of the buffer's repo, or `fireline-no-git-icon'
;;
;; The pure functions (`fireline-git-info', `fireline-position-string',
;; `fireline-thumb-string', `fireline-bar-string') carry the logic and are tested in
;; fireline/tests/.  `fireline-mode-line' is the `mode-line-format' entry that uses them.
;; No key bindings live here; bindings go in keybinds.el.

(require 'subr-x)

(defgroup fireline nil
  "A custom bottom bar."
  :group 'mode-line)

(defcustom fireline-no-git-icon "∅"
  "Shown in the git slot when the buffer is not inside a git repository."
  :type 'string
  :group 'fireline)

(defvar fireline--git-cache (make-hash-table :test 'equal)
  "Cache of git info, keyed by directory.  Value is the info string, or `none'.")

(defun fireline-invalidate-git-cache (&optional directory)
  "Forget cached git info for DIRECTORY, or for all directories when nil."
  (if directory
      (remhash (file-name-as-directory (expand-file-name directory)) fireline--git-cache)
    (clrhash fireline--git-cache)))

(defun fireline--run-git (directory &rest args)
  "Run git with ARGS in DIRECTORY, returning trimmed stdout, or nil on failure."
  (let ((default-directory (file-name-as-directory directory)))
    (with-temp-buffer
      (when (zerop (apply #'call-process "git" nil t nil args))
        (string-trim (buffer-string))))))

(defun fireline-git-info (directory)
  "Return `BRANCH : SHORTHASH' for the repo containing DIRECTORY, or nil.
The result is cached per directory, so the mode line never runs git on redisplay."
  (let* ((key (file-name-as-directory (expand-file-name directory)))
         (cached (gethash key fireline--git-cache 'missing)))
    (if (not (eq cached 'missing))
        (unless (eq cached 'none) cached)
      (let* ((branch (fireline--run-git key "rev-parse" "--abbrev-ref" "HEAD"))
             (hash   (and branch (fireline--run-git key "rev-parse" "--short" "HEAD")))
             (info   (and branch hash (not (string-empty-p branch))
                          (format "%s : %s" branch hash))))
        (puthash key (or info 'none) fireline--git-cache)
        info))))

(defun fireline-position-string ()
  "Return the point position as LINE:COLUMN (1-based), e.g. `1:1'."
  (format "%d:%d" (line-number-at-pos) (1+ (current-column))))

(defun fireline-thumb-string ()
  "Return the scroll-thumb icon from the statuscolumn, or \"\" if it is not loaded."
  (if (fboundp 'sc--slice-icon)
      (or (sc--slice-icon) "")
    (progn
      (display-warning 'fireline
                       "sc--slice-icon not loaded (statuscolumn.el); thumb is blank."
                       :warning)
      "")))

(defun fireline-bar-string ()
  "Return the whole bar: thumb, position, then git (or the fallback icon)."
  (let* ((dir (or (and buffer-file-name (file-name-directory buffer-file-name))
                  default-directory))
         (git (or (fireline-git-info dir) fireline-no-git-icon)))
    (string-join (list (fireline-thumb-string)
                       (fireline-position-string)
                       git)
                 "  ")))

(defun fireline-mode-line ()
  "The `mode-line-format' entry for the bar.  Evaluated on each redisplay."
  (fireline-bar-string))

;;;###autoload
(defun fireline-enable ()
  "Make the fireline bar the mode line in every buffer.
Replaces the stock `mode-line-format' with the single fireline entry."
  (setq-default mode-line-format '((:eval (fireline-mode-line)))))

(fireline-enable)

(provide 'fireline)
;;; fireline.el ends here
