;;; bookmarks.el --- bookmark -> statuscolumn line mapping -*- lexical-binding: t; -*-
;;
;; =============================================================================
;;  bookmarks.el — map Emacs bookmarks to statuscolumn lines
;;
;;  PURPOSE:
;;    The statuscolumn draws a bookmark icon on any line the current buffer's
;;    file (or buffer, for non-file buffers) has a bookmark on.  This plugin
;;    owns that mapping and its cache; the statuscolumn only asks it "which
;;    glyph for this line?".  Functions only — key bindings live in keybinds.el.
;;
;;  WHY A SEPARATE PLUGIN:
;;    The statuscolumn (statuscolumn.el) has no knowledge of bookmarks; it
;;    calls `bookmarks-line-glyph'.  Keeping the bookmark logic here lets the
;;    statuscolumn stay focused on labels/layout, and gives the bookmark code
;;    its own test suite (bookmarks/tests/).
;;
;;  BOOKMARK MODEL (Emacs 31):
;;    A bookmark record is an alist with `(filename . PATH)' or a buffer slot
;;    and a `(position . POS)' integer.  There is NO live marker in the record,
;;    and POS is a static snapshot.  So this plugin keeps its own marker per
;;    matched bookmark (created at POS) and resolves lines from those markers,
;;    which move with the text as you edit.  On save, the marker positions are
;;    written back with `bookmark-set-position' so the saved file stays correct.
;;
;;  CACHE:
;;    `bookmarks--cache' maps buffer -> list of (BOOKMARK-NAME . MARKER).  The
;;    expensive part (walking `bookmark-alist') runs once per buffer, then the
;;    cheap part (resolving marker lines) runs each refresh.  Invalidated on
;;    bookmark set/delete/rename and when the buffer is killed.
;; =============================================================================

(require 'bookmark)
(require 'cl-lib)

;; ── Glyphs (written as codepoints so they cannot be corrupted in transit) ───

(defconst bookmarks-glyph-single (string #xF00C0)
  "Statuscolumn glyph for a line with exactly one bookmark (U+F00C0).")

(defconst bookmarks-glyph-multi (string #xF0E15)
  "Statuscolumn glyph for a line with two or more bookmarks (U+F0E15).")

;; ── Cache ───────────────────────────────────────────────────────────────────

(defvar bookmarks--cache (make-hash-table :test 'eq)
  "Per-buffer cache: buffer -> list of (BOOKMARK-NAME . MARKER).
The marker is created once per buffer at the bookmark's saved position, then
resolved live so line positions stay correct as the text is edited.")

(defun bookmarks--same-file-p (record buffer)
  "Non-nil when RECORD is a file bookmark for BUFFER's file.
Compared canonically (file-truename) because the config visits truenames."
  (when-let* ((buf-file (buffer-file-name buffer))
             (bm-file (bookmark-get-filename record)))
    (equal (file-truename buf-file) (file-truename bm-file))))

(defun bookmarks--same-buffer-name-p (record buffer)
  "Non-nil when RECORD is a non-file bookmark recorded for BUFFER by name."
  (and (not (buffer-file-name buffer))
       (let ((bm-buf (bookmark-prop-get record 'buffer-name)))
         (and (stringp bm-buf)
              (equal bm-buf (buffer-name buffer))))))

(defun bookmarks--record-matches-p (record buffer)
  "Non-nil when RECORD belongs to BUFFER.
File buffers match by canonical filename; non-file buffers match by name."
  (if (buffer-file-name buffer)
      (bookmarks--same-file-p record buffer)
    (bookmarks--same-buffer-name-p record buffer)))

(defun bookmarks--build-cache (buffer)
  "Build and store the (NAME . MARKER) list for BUFFER, from `bookmark-alist'.
A marker is created at each matching bookmark's saved position.  Bookmarks
with no usable position are skipped (the icon never waits on an unopened file).
Existing live markers are preserved so an edit does not reset them."
  (let ((old (gethash buffer bookmarks--cache))
        (entries nil))
    (dolist (record bookmark-alist)
      (let ((name (car record)))
        (when (bookmarks--record-matches-p record buffer)
          (let* ((existing (cdr (assoc name old)))
                 (pos (bookmark-get-position record))
                 (marker
                  (cond
                   ;; Reuse a live marker that still points into this buffer.
                   ((and (markerp existing)
                         (eq (marker-buffer existing) buffer))
                    existing)
                   ;; Otherwise create one at the saved static position.
                   ((and (integerp pos)
                         (> pos 0)
                         (<= pos (point-max)))
                    (let ((m (copy-marker pos)))
                      (set-marker m pos buffer)
                      m))
                   (t nil))))
            (when marker (push (cons name marker) entries))))))
    (setq entries (nreverse entries))
    (puthash buffer entries bookmarks--cache)
    entries))

(defun bookmarks--entries (buffer)
  "Return the cached (NAME . MARKER) list for BUFFER, building it if absent."
  (or (gethash buffer bookmarks--cache)
      (bookmarks--build-cache buffer)))

(defun bookmarks--line-bookmarks (&optional buffer)
  "Return a hash table LINE-NUMBER -> COUNT of bookmarks for BUFFER.
BUFFER defaults to the current buffer.  Markers are resolved live, so line
numbers stay correct after edits.  Only markers that point into BUFFER count."
  (let* ((buffer (or buffer (current-buffer)))
         (map (make-hash-table :test 'eql)))
    (dolist (entry (bookmarks--entries buffer))
      (let ((marker (cdr entry)))
        (when (and (markerp marker)
                   (eq (marker-buffer marker) buffer))
          (let ((line (with-current-buffer buffer
                        (line-number-at-pos (marker-position marker)))))
            (puthash line (1+ (gethash line map 0)) map)))))
    map))

(defun bookmarks-line-glyph (count)
  "Return the statuscolumn glyph for a line with COUNT bookmarks, or nil.
0 -> nil (no icon); 1 -> `bookmarks-glyph-single'; 2+ -> `bookmarks-glyph-multi'."
  (cond ((or (null count) (zerop count)) nil)
        ((= count 1) bookmarks-glyph-single)
        (t bookmarks-glyph-multi)))

;; ── Invalidation ────────────────────────────────────────────────────────────

(defun bookmarks-invalidate (&optional buffer)
  "Drop the cached bookmark list for BUFFER, or for every buffer when nil.
The next `bookmarks--line-bookmarks' call rebuilds it from `bookmark-alist'."
  (if buffer
      (remhash buffer bookmarks--cache)
    (clrhash bookmarks--cache)))

;; ── Keeping the saved positions fresh ───────────────────────────────────────

(defun bookmarks-sync-positions (&optional buffer)
  "Write BUFFER's live marker positions back to `bookmark-alist'.
Calling this before the bookmark file is saved keeps the on-disk positions
current after edits, so the icon is right on the next visit too.  BUFFER
defaults to the current buffer."
  (let ((buffer (or buffer (current-buffer))))
    (dolist (entry (gethash buffer bookmarks--cache))
      (let ((marker (cdr entry)))
        (when (and (markerp marker)
                   (eq (marker-buffer marker) buffer)
                   (bookmark-get-position (assoc (car entry) bookmark-alist)))
          (bookmark-set-position (assoc (car entry) bookmark-alist)
                                 (marker-position marker)))))))

;; ── Refresh wiring ──────────────────────────────────────────────────────────
;; Bookmark commands change the set of bookmarks, so the cache must be rebuilt
;; and the statuscolumn redrawn, or the icon would be stale.

(defun bookmarks--refresh-all ()
  "Invalidate every buffer's cache and force a statuscolumn redraw."
  (bookmarks-invalidate)
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when (and (boundp 'sc-mode) sc-mode
                 (fboundp 'sc--init))
        (sc--init)))))

(defun bookmarks--after-command (&rest _)
  "Refresh the statuscolumn after a bookmark command changes the bookmark set."
  (bookmarks--refresh-all))

(defun bookmarks-refresh-now ()
  "Public entry: rebuild bookmark caches and redraw the statuscolumn now.
Call this after any operation that changes bookmarks."
  (interactive)
  (bookmarks--refresh-all))

(with-eval-after-load 'bookmark
  (dolist (fn '(bookmark-set bookmark-delete bookmark-rename
                bookmark-jump bookmark-save bookmark-bmenu-delete
                bookmark-bmenu-rename bookmark-bmenu-execute-deletions))
    (advice-add fn :after #'bookmarks--after-command)))

;; Sync live positions into the bookmark records on save, so the saved file
;; reflects the current locations (bookmark positions are otherwise static).
(add-hook 'after-save-hook
          (lambda ()
            (when (buffer-file-name)
              (bookmarks-sync-positions (current-buffer)))))

;; Drop a buffer's cache when it dies.
(add-hook 'kill-buffer-hook
          (lambda () (bookmarks-invalidate (current-buffer))))

(provide 'bookmarks)
;;; bookmarks.el ends here
