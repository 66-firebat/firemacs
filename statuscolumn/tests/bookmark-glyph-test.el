;;; bookmark-glyph-test.el --- statuscolumn renders bookmark icons -*- lexical-binding: t; -*-
;;
;; Integration: the statuscolumn's icon slot is filled by `sc--bookmark-glyph',
;; which delegates to the bookmarks plugin.  A bookmarked line shows the icon
;; (single F00C0 / multi F0E15) in the slot the old `?' mark stub used.
;;
;; Run: statuscolumn/tests/run.sh   (headless).  Loads the bookmarks plugin too.

(require 'ert)
(require 'cl-lib)

(defconst sc-bm-test--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory)))))

;; statuscolumn.el and vai are already loaded by run.sh.  Load the bookmarks
;; plugin by real path so sc--bookmark-glyph can delegate to it.
(load (expand-file-name "../bookmarks/bookmarks.el" sc-bm-test--root) nil 'nomessage)

(defconst sc-bm-test--single (string #xF00C0))
(defconst sc-bm-test--multi  (string #xF0E15))

(defmacro sc-bm-test--with-bookmark-file (&rest body)
  "Run BODY with a throwaway bookmark state."
  (declare (indent 0) (debug t))
  `(let* ((tmpdir (make-temp-file "sc-bm-" t))
          (bookmark-default-file (expand-file-name "bookmarks" tmpdir))
          (bookmark-alist nil))
     (unwind-protect
         (progn ,@body)
       (delete-directory tmpdir t))))

(ert-deftest sc/bookmark-slot-blank-without-bookmark ()
  "A line with no bookmark renders a blank icon slot (no `?')."
  (sc-bm-test--with-bookmark-file
    (let* ((dir (make-temp-file "sc-bm-files-" t))
           (file (expand-file-name "a.txt" dir)))
      (unwind-protect
          (progn
            (with-temp-file file (insert "one\ntwo\n"))
            (with-current-buffer (find-file-noselect file)
              (should-not (sc--bookmark-glyph (point-min)))
              ;; The rendered non-current prefix must NOT contain `?'.
              (should-not (string-match-p "?" (sc--lab-str "a " nil)))))
        (delete-directory dir t)))))

(ert-deftest sc/bookmark-slot-shows-single-icon ()
  "A line with one bookmark renders the single-bookmark glyph in the slot."
  (sc-bm-test--with-bookmark-file
    (let* ((dir (make-temp-file "sc-bm-files-" t))
           (file (expand-file-name "a.txt" dir)))
      (unwind-protect
          (progn
            (with-temp-file file (insert "one\ntwo\nthree\n"))
            (push (list "bm1" (cons 'filename file) (cons 'position 1))
                  bookmark-alist)
            (with-current-buffer (find-file-noselect file)
              (let ((glyph (sc--bookmark-glyph (point-min))))
                (should (equal glyph sc-bm-test--single))
                ;; The rendered prefix carries the glyph in the slot.
                (should (string-match-p (regexp-quote sc-bm-test--single)
                                        (sc--lab-str "a " glyph))))))
        (delete-directory dir t)))))

(ert-deftest sc/bookmark-slot-shows-multi-icon ()
  "A line with 2+ bookmarks renders the multi-bookmark glyph in the slot."
  (sc-bm-test--with-bookmark-file
    (let* ((dir (make-temp-file "sc-bm-files-" t))
           (file (expand-file-name "a.txt" dir)))
      (unwind-protect
          (progn
            (with-temp-file file (insert "one\ntwo\n"))
            (push (list "bm1" (cons 'filename file) (cons 'position 1)) bookmark-alist)
            (push (list "bm2" (cons 'filename file) (cons 'position 1)) bookmark-alist)
            (with-current-buffer (find-file-noselect file)
              (should (equal (sc--bookmark-glyph (point-min)) sc-bm-test--multi))))
        (delete-directory dir t)))))

(provide 'bookmark-glyph-test)
;;; bookmark-glyph-test.el ends here
