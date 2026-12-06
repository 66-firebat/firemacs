;;; fireline-test.el --- behaviour of fireline.el -*- lexical-binding: t; -*-
;;
;; Run via fireline/tests/run.sh.  Each test works in its own temp directory or buffer
;; and does not depend on the surrounding Emacs session.

(require 'ert)
(require 'cl-lib)

(defconst fireline-test--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory))))
  "The fireline/ directory.")

(load (expand-file-name "fireline.el" fireline-test--root) nil 'nomessage)

;; ---------------------------------------------------------------------------
;;  Helpers
;; ---------------------------------------------------------------------------

(defmacro fireline-test--with-git-repo (&rest body)
  "Run BODY inside a fresh git repo with one commit.  `default-directory' is the repo."
  (declare (indent 0))
  `(let ((dir (make-temp-file "fireline-repo-" t)))
     (unwind-protect
         (let ((default-directory (file-name-as-directory dir)))
           (call-process "git" nil nil nil "init" "-q" "-b" "main")
           (call-process "git" nil nil nil "config" "user.email" "t@t")
           (call-process "git" nil nil nil "config" "user.name" "t")
           (with-temp-file (expand-file-name "f.txt" dir) (insert "x\n"))
           (call-process "git" nil nil nil "add" "f.txt")
           (call-process "git" nil nil nil "commit" "-q" "-m" "init")
           ,@body)
       (delete-directory dir t))))

(defmacro fireline-test--with-plain-dir (&rest body)
  "Run BODY in a temp directory that is not inside any git repository."
  (declare (indent 0))
  `(let ((dir (make-temp-file "fireline-plain-" t)))
     (unwind-protect
         (let ((default-directory (file-name-as-directory dir)))
           ,@body)
       (delete-directory dir t))))

;; ---------------------------------------------------------------------------
;;  Git segment: branch and short commit
;; ---------------------------------------------------------------------------

(ert-deftest fireline/git-info-in-repo-is-branch-colon-commit ()
  "Inside a repo the segment reads `BRANCH : SHORTHASH', like `main : f7f7e27'."
  (fireline-test--with-git-repo
    (let* ((info (fireline-git-info default-directory))
           (hash (string-trim
                  (with-output-to-string
                    (with-current-buffer standard-output
                      (call-process "git" nil t nil "rev-parse" "--short" "HEAD"))))))
      (should (equal info (format "main : %s" hash))))))

(ert-deftest fireline/git-info-outside-repo-is-nil ()
  "Outside any repo there is no git info, so the bar shows the fallback icon."
  (fireline-test--with-plain-dir
    (should (null (fireline-git-info default-directory)))))

(ert-deftest fireline/git-info-is-cached-per-directory ()
  "A second lookup for the same directory returns the cached value without running git."
  (fireline-test--with-git-repo
    (fireline-git-info default-directory)
    (cl-letf (((symbol-function 'call-process)
               (lambda (&rest _) (error "git should not run on a cache hit"))))
      (should (stringp (fireline-git-info default-directory))))))

(ert-deftest fireline/git-info-cache-refresh-after-commit ()
  "After a new commit, the cache is refreshed and the short hash changes."
  (fireline-test--with-git-repo
    (let ((before (fireline-git-info default-directory)))
      (fireline-invalidate-git-cache default-directory)
      (with-temp-file (expand-file-name "g.txt" default-directory) (insert "y\n"))
      (call-process "git" nil nil nil "add" "g.txt")
      (call-process "git" nil nil nil "commit" "-q" "-m" "second")
      (let ((after (fireline-git-info default-directory)))
        (should-not (equal before after))))))

;; ---------------------------------------------------------------------------
;;  Position segment: line:column
;; ---------------------------------------------------------------------------

(ert-deftest fireline/position-is-line-colon-column ()
  "The position segment reads LINE:COLUMN, with 1-based column, e.g. `1:1'."
  (with-temp-buffer
    (insert "one\ntwo\nthree")
    (goto-char (point-min))
    (should (equal (fireline-position-string) "1:1"))
    (forward-line 1)
    (forward-char 2)
    (should (equal (fireline-position-string) "2:3"))))

;; ---------------------------------------------------------------------------
;;  Thumb segment
;; ---------------------------------------------------------------------------

(ert-deftest fireline/thumb-uses-statuscolumn-slice-icon ()
  "The thumb icon is the statuscolumn's slice icon, so the two always match."
  (cl-letf (((symbol-function 'sc--slice-icon) (lambda () "THUMB")))
    (should (equal (fireline-thumb-string) "THUMB"))))

;; ---------------------------------------------------------------------------
;;  Assembled bar
;; ---------------------------------------------------------------------------

(ert-deftest fireline/bar-has-thumb-position-and-git-in-order ()
  "The bar reads thumb, position, then git, left to right, in one string."
  (fireline-test--with-git-repo
    (with-temp-buffer
      (setq default-directory (file-name-as-directory dir))
      (insert "alpha\n")
      (goto-char (point-min))
      (cl-letf (((symbol-function 'sc--slice-icon) (lambda () "THUMB")))
        (let* ((bar (fireline-bar-string))
               (t-pos (string-match "THUMB" bar))
               (p-pos (string-match "1:1" bar))
               (g-pos (string-match "main :" bar)))
          (should (and t-pos p-pos g-pos))
          (should (< t-pos p-pos))
          (should (< p-pos g-pos)))))))

(ert-deftest fireline/bar-uses-fallback-outside-git ()
  "Outside a repo the git slot shows the fallback icon, not a branch name."
  (fireline-test--with-plain-dir
    (with-temp-buffer
      (setq default-directory (file-name-as-directory dir))
      (cl-letf (((symbol-function 'sc--slice-icon) (lambda () "THUMB")))
        (let ((bar (fireline-bar-string)))
          (should (string-match-p (regexp-quote fireline-no-git-icon) bar))
          (should-not (string-match-p "main :" bar)))))))

(ert-deftest fireline/is-the-active-mode-line ()
  "fireline-mode-line must be in the global mode-line-format, so every buffer shows the bar."
  (should (member '(:eval (fireline-mode-line)) (default-value 'mode-line-format))))

(provide 'fireline-test)
;;; fireline-test.el ends here
