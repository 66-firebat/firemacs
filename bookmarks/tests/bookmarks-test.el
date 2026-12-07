;;; bookmarks-test.el --- tests for the bookmarks plugin -*- lexical-binding: t; -*-
;;
;; Run: bookmarks/tests/run.sh   (headless)
;;
;; Contract:
;;   - bookmarks--line-bookmarks (buf) returns a hash: line-number -> count of
;;     bookmarks on that line, for the current buffer only.
;;   - File buffers match bookmarks by canonical filename; non-file buffers
;;     match by buffer name.
;;   - Per-buffer cache holds the bookmarked NAME list (expensive to enumerate);
;;     markers are resolved live, so line positions stay correct as text moves.
;;   - bookmarks-line-glyph returns the icon for a line: single "F00C0",
;;     multi "F0E15", none -> nil.
;;   - bookmarks-invalidate clears the cache for a buffer (or all).

(require 'ert)
(require 'cl-lib)

(defconst bookmarks-test--root
  (file-name-directory
   (directory-file-name
    (file-name-directory (or load-file-name buffer-file-name default-directory))))
  "The bookmarks/ directory.")

(load (expand-file-name "bookmarks.el" bookmarks-test--root) nil 'nomessage)

;; Glyph codepoints the plugin must use (written as codepoints, not pasted).
(defconst bookmarks-test--single (string #xF00C0))
(defconst bookmarks-test--multi  (string #xF0E15))

;; ── Test fixture: a private bookmark file so real ones are never touched ────

(defmacro bookmarks-test--with-bookmark-file (&rest body)
  "Run BODY with a throwaway `bookmark-default-file' and a clean bookmark state."
  (declare (indent 0) (debug t))
  `(let* ((tmpdir (make-temp-file "bookmarks-test-" t))
          (bookmark-default-file (expand-file-name "bookmarks" tmpdir))
          (bookmark-alist nil))
     (unwind-protect
         (progn ,@body)
       (delete-directory tmpdir t))))

(defun bookmarks-test--make-file-bookmark (name filename position)
  "Add a realistic FILE bookmark NAME at FILENAME:POSITION.
The record stores a static `position` integer (no live marker), matching what
`bookmark-set' actually records; the plugin is responsible for live tracking."
  (push (list name
              (cons 'filename filename)
              (cons 'position position))
        bookmark-alist)
  position)

(defun bookmarks-test--write-file (dir name content)
  "Write CONTENT to NAME in DIR and return the file path."
  (let ((path (expand-file-name name dir)))
    (with-temp-file path (insert content))
    path))

;; ── Line mapping: single file bookmark ─────────────────────────────────────

(ert-deftest bookmarks/line-map-single-bookmark ()
  "A file bookmark maps to its line number in the buffer."
  (bookmarks-test--with-bookmark-file
    (let* ((dir (make-temp-file "bm-files-" t))
           (file (bookmarks-test--write-file dir "a.txt" "one\ntwo\nthree\n")))
      (unwind-protect
          (progn
            (bookmarks-test--make-file-bookmark "bm1" file 9) ; start of "three" (line 3)
            (with-current-buffer (find-file-noselect file)
              (let ((map (bookmarks--line-bookmarks (current-buffer))))
                (should (hash-table-p map))
                (should (= (gethash 3 map 0) 1)))))
        (delete-directory dir t)))))

;; ── Multi-bookmark on one line counts as 2 ─────────────────────────────────

(ert-deftest bookmarks/line-map-multi-bookmark-counts ()
  "Two bookmarks on the same line yield a count of 2 for that line."
  (bookmarks-test--with-bookmark-file
    (let* ((dir (make-temp-file "bm-files-" t))
           (file (bookmarks-test--write-file dir "a.txt" "one\ntwo\nthree\n")))
      (unwind-protect
          (progn
            (bookmarks-test--make-file-bookmark "bm1" file 5) ; line 2
            (bookmarks-test--make-file-bookmark "bm2" file 5) ; line 2 again
            (with-current-buffer (find-file-noselect file)
              (let ((map (bookmarks--line-bookmarks (current-buffer))))
                (should (= (gethash 2 map 0) 2)))))
        (delete-directory dir t)))))

;; ── Only the current buffer's file is counted ──────────────────────────────

(ert-deftest bookmarks/line-map-ignores-other-files ()
  "Bookmarks in a different file are not counted for this buffer."
  (bookmarks-test--with-bookmark-file
    (let* ((dir (make-temp-file "bm-files-" t))
           (file-a (bookmarks-test--write-file dir "a.txt" "one\ntwo\n"))
           (file-b (bookmarks-test--write-file dir "b.txt" "uno\ndos\n")))
      (unwind-protect
          (progn
            (bookmarks-test--make-file-bookmark "bm-b" file-b 1) ; bookmark in b.txt
            (with-current-buffer (find-file-noselect file-a)
              (let ((map (bookmarks--line-bookmarks (current-buffer))))
                (should (= (hash-table-count map) 0)))))
        (delete-directory dir t)))))

;; ── Non-file buffer matched by buffer name ─────────────────────────────────

(ert-deftest bookmarks/line-map-non-file-by-buffer-name ()
  "A non-file buffer matches a bookmark recorded by its buffer name."
  (bookmarks-test--with-bookmark-file
    (with-current-buffer (get-buffer-create "*bm-scratch*")
      (insert "alpha\nbeta\ngamma\n")
      (goto-char (point-min))
      (forward-line 1)                    ; start of "beta" (line 2)
      (push (list "scratch-bm"
                  (cons 'buffer-name "*bm-scratch*")
                  (cons 'position (point)))
            bookmark-alist)
      (let ((map (bookmarks--line-bookmarks (current-buffer))))
        (should (= (gethash 2 map 0) 1)))
      (kill-buffer (current-buffer)))))

;; ── Cache holds per-buffer (name . marker) pairs ───────────────────────────

(ert-deftest bookmarks/live-marker-survives-edit ()
  "The plugin owns a marker per matched bookmark, so a line stays correct after
an edit above the bookmarked position (bookmark positions are static, so the
plugin tracks them with its own markers)."
  (bookmarks-test--with-bookmark-file
    (let* ((dir (make-temp-file "bm-files-" t))
           (file (bookmarks-test--write-file dir "a.txt" "one\ntwo\nthree\n")))
      (unwind-protect
          (progn
            (bookmarks-test--make-file-bookmark "bm1" file 9) ; "three", line 3
            (with-current-buffer (find-file-noselect file)
              ;; First resolve, populates the cache and creates our marker.
              (should (gethash 3 (bookmarks--line-bookmarks (current-buffer))))
              ;; Insert a line at the top: our marker moves with the text.
              (goto-char (point-min))
              (insert "zero\n")
              ;; Re-resolve from the SAME cache (markers live): now line 4.
              (let ((map (bookmarks--line-bookmarks (current-buffer))))
                (should (gethash 4 map))
                (should-not (gethash 3 map)))))
        (delete-directory dir t)))))

(ert-deftest bookmarks/cache-stores-name-marker-pairs ()
  "The per-buffer cache stores (name . marker) pairs, not line numbers."
  (bookmarks-test--with-bookmark-file
    (let* ((dir (make-temp-file "bm-files-" t))
           (file (bookmarks-test--write-file dir "a.txt" "one\ntwo\n")))
      (unwind-protect
          (progn
            (bookmarks-test--make-file-bookmark "bm1" file 1)
            (with-current-buffer (find-file-noselect file)
              (bookmarks--line-bookmarks (current-buffer)) ; populate
              (let ((cached (gethash (current-buffer) bookmarks--cache)))
                (should (consp cached))
                (should (equal (car (car cached)) "bm1"))
                (should (markerp (cdr (car cached)))))))
        (delete-directory dir t)))))

;; ── Invalidation ───────────────────────────────────────────────────────────

(ert-deftest bookmarks/invalidate-clears-cache ()
  "bookmarks-invalidate empties the per-buffer cache so it is rebuilt."
  (bookmarks-test--with-bookmark-file
    (let* ((dir (make-temp-file "bm-files-" t))
           (file (bookmarks-test--write-file dir "a.txt" "one\ntwo\n")))
      (unwind-protect
          (progn
            (bookmarks-test--make-file-bookmark "bm1" file 1)
            (with-current-buffer (find-file-noselect file)
              (bookmarks--line-bookmarks (current-buffer)) ; populate
              (should (gethash (current-buffer) bookmarks--cache))
              (bookmarks-invalidate (current-buffer))
              (should-not (gethash (current-buffer) bookmarks--cache))
              ;; Rebuilds correctly after invalidation.
              (should (gethash 1 (bookmarks--line-bookmarks (current-buffer))))))
        (delete-directory dir t)))))

;; ── Glyph selection ────────────────────────────────────────────────────────

(ert-deftest bookmarks/glyph-none-when-no-bookmark ()
  "No bookmarks on a line -> nil glyph."
  (should-not (bookmarks-line-glyph 0)))

(ert-deftest bookmarks/glyph-single ()
  "One bookmark on a line -> the single-bookmark glyph (U+F00C0)."
  (should (equal (bookmarks-line-glyph 1) bookmarks-test--single)))

(ert-deftest bookmarks/glyph-multi ()
  "Two or more bookmarks on a line -> the multi-bookmark glyph (U+F0E15)."
  (should (equal (bookmarks-line-glyph 2) bookmarks-test--multi))
  (should (equal (bookmarks-line-glyph 5) bookmarks-test--multi)))

(provide 'bookmarks-test)
;;; bookmarks-test.el ends here
