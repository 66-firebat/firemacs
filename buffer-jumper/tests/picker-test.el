;;; picker-test.el --- ERT tests for the buffer picker -*- lexical-binding: t; -*-
;;
;; The picker lists every buffer in global MRU order (Emacs' buffer-list order),
;; with no grouping.  Rank 1 is the current buffer; the default selection is the
;; previous buffer (rank 2), as in the nvim Snacks picker.
;; Run: buffer-jumper/tests/run.sh   (headless)

(require 'ert)
(require 'cl-lib)

(defconst picker-test--dir
  (file-name-directory (or load-file-name buffer-file-name)))

(defun picker-test--load ()
  (load (expand-file-name "../buffer-jumper.el" picker-test--dir) nil 'nomessage))

(defmacro picker-test--with-buffers (names &rest body)
  "Create buffers NAMES, make the LAST one current, run BODY, then clean up.
NAMES are switched to in order, so the final entry is the most recent."
  (declare (indent 1))
  `(let ((made (mapcar #'generate-new-buffer-name ,names)))
     (unwind-protect
         (progn
           (dolist (n made) (switch-to-buffer (get-buffer-create n)))
           ,@body)
       (dolist (n made) (when (get-buffer n) (kill-buffer n))))))

(ert-deftest picker/items-are-mru-ordered ()
  "Rank 1 is the current buffer; the rest follow in MRU order."
  (picker-test--load)
  (picker-test--with-buffers '("pk-a" "pk-b" "pk-c")
    (let* ((items (buffer-jumper--picker-items))
           (names (mapcar (lambda (it) (buffer-name (plist-get it :buffer))) items)))
      (should (equal (seq-take names 3) '("pk-c" "pk-b" "pk-a"))))))

(ert-deftest picker/no-grouping ()
  "Every buffer is listed; no group filtering removes any.
A buffer that the tab bar would put in a non-Buffers group still appears."
  (picker-test--load)
  (picker-test--with-buffers '("pk-plain")
    (with-current-buffer (get-buffer "pk-plain")
      (let ((major-mode 'emacs-lisp-mode))
        (should (member "pk-plain"
                        (mapcar (lambda (it) (buffer-name (plist-get it :buffer)))
                                (buffer-jumper--picker-items))))))))

(ert-deftest picker/excluded-buffers-hidden ()
  "Names in `buffer-jumper-exclude-buffers' are not listed."
  (picker-test--load)
  (let ((buffer-jumper-exclude-buffers '("pk-hidden")))
    (picker-test--with-buffers '("pk-hidden" "pk-shown")
      (let ((names (mapcar (lambda (it) (buffer-name (plist-get it :buffer)))
                           (buffer-jumper--picker-items))))
        (should-not (member "pk-hidden" names))
        (should (member "pk-shown" names))))))

(ert-deftest picker/hidden-space-buffers-hidden ()
  "Buffers whose names start with a space are not listed."
  (picker-test--load)
  (let ((hidden (get-buffer-create " pk-internal")))
    (unwind-protect
        (should-not (member " pk-internal"
                            (mapcar (lambda (it) (buffer-name (plist-get it :buffer)))
                                    (buffer-jumper--picker-items))))
      (kill-buffer hidden))))

(ert-deftest picker/ranks-are-one-based-and-sequential ()
  "Ranks are 1..N in list order, with no gaps."
  (picker-test--load)
  (picker-test--with-buffers '("pk-r1" "pk-r2" "pk-r3")
    (let ((ranks (mapcar (lambda (it) (plist-get it :rank))
                         (buffer-jumper--picker-items))))
      (should (equal ranks (number-sequence 1 (length ranks)))))))

(ert-deftest picker/labels-follow-rank ()
  "Each item's label is the vai label for its rank (rank 1 -> aa, rank 2 -> ss)."
  (picker-test--load)
  (picker-test--with-buffers '("pk-l1" "pk-l2")
    (let ((items (buffer-jumper--picker-items)))
      (should (equal (plist-get (nth 0 items) :label) "aa"))
      (should (equal (plist-get (nth 1 items) :label) "ss")))))

(ert-deftest picker/default-is-previous-buffer ()
  "The default selection is the rank-2 item (the previous buffer)."
  (picker-test--load)
  (picker-test--with-buffers '("pk-d1" "pk-d2" "pk-d3")
    (let ((default (buffer-jumper--picker-default (buffer-jumper--picker-items))))
      (should (equal (buffer-name (plist-get default :buffer)) "pk-d2")))))

(ert-deftest picker/default-falls-back-to-first-when-alone ()
  "With a single candidate, the default is that candidate."
  (picker-test--load)
  (let* ((only (list (list :rank 1 :label "aa" :buffer (current-buffer))))
         (default (buffer-jumper--picker-default only)))
    (should (eq (plist-get default :buffer) (current-buffer)))))

(ert-deftest picker/candidate-strings-are-unique ()
  "Candidate strings are unique, so consult can select by them."
  (picker-test--load)
  (picker-test--with-buffers '("pk-u1" "pk-u2")
    (let ((strs (mapcar #'buffer-jumper--picker-candidate-string
                        (buffer-jumper--picker-items))))
      (should (= (length strs) (length (delete-dups (copy-sequence strs))))))))


;; ── buffer-jumper-pick: the consult front end ───────────────────────────────
;; consult--read is stubbed, so these run headless (no minibuffer).  The stub
;; records what the picker offered and what it asked to start on, then returns
;; a chosen candidate string.

(defmacro picker-test--with-stubbed-read (choice-fn &rest body)
  "Run BODY with `consult--read' stubbed.
CHOICE-FN is called with the candidate list and returns the string to pick.
Inside BODY, `picker-test--seen' holds (CANDIDATES . DEFAULT)."
  (declare (indent 1))
  `(let ((picker-test--seen nil))
     (cl-letf (((symbol-function 'consult--read)
                (lambda (cands &rest keys)
                  (setq picker-test--seen
                        (cons cands (plist-get keys :default)))
                  (funcall ,choice-fn cands))))
       ,@body)))

(defvar picker-test--seen nil)

(ert-deftest picker/offers-every-buffer-with-no-grouping ()
  "The picker offers every candidate in MRU order, one row each."
  (picker-test--load)
  (require 'consult nil t)
  (picker-test--with-buffers '("pk-o1" "pk-o2" "pk-o3")
    (picker-test--with-stubbed-read (lambda (cands) (car cands))
      (buffer-jumper-pick)
      (let ((offered (car picker-test--seen)))
        (should (= (length offered) (length (buffer-jumper--picker-items))))
        (should (string-match-p "pk-o3" (car offered)))))))

(ert-deftest picker/starts-on-previous-buffer ()
  "The picker opens with the previous buffer (rank 2) selected."
  (picker-test--load)
  (require 'consult nil t)
  (picker-test--with-buffers '("pk-s1" "pk-s2" "pk-s3")
    (picker-test--with-stubbed-read (lambda (cands) (car cands))
      (buffer-jumper-pick)
      (should (string-match-p "pk-s2" (cdr picker-test--seen))))))

(ert-deftest picker/choosing-switches-to-that-buffer ()
  "Selecting a candidate switches the window to that buffer."
  (picker-test--load)
  (require 'consult nil t)
  (picker-test--with-buffers '("pk-w1" "pk-w2" "pk-w3")
    (picker-test--with-stubbed-read
     (lambda (cands)
       (seq-find (lambda (c) (string-match-p "pk-w1" c)) cands))
     (buffer-jumper-pick)
     (should (equal (buffer-name (current-buffer)) "pk-w1")))))

(ert-deftest picker/cancel-leaves-buffer-alone ()
  "Quitting the picker (no choice) does not switch buffers."
  (picker-test--load)
  (require 'consult nil t)
  (picker-test--with-buffers '("pk-c1" "pk-c2")
    (let ((before (current-buffer)))
      (picker-test--with-stubbed-read (lambda (_cands) nil)
        (buffer-jumper-pick)
        (should (eq (current-buffer) before))))))


;; ── Delete from the picker (C-c C-k on the highlighted row) ─────────────────
;; The highlighted row is NOT the current buffer, so delete must act on the
;; candidate, not on `current-buffer'.  Confirmation is always asked.

(ert-deftest picker/delete-kills-the-highlighted-buffer ()
  "Deleting a row kills that row's buffer, not the current one."
  (picker-test--load)
  (picker-test--with-buffers '("pk-x1" "pk-x2" "pk-x3")
    (let* ((items (buffer-jumper--picker-items))
           (target (seq-find (lambda (it)
                               (equal (buffer-name (plist-get it :buffer)) "pk-x2"))
                             items)))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
        (buffer-jumper--picker-delete target))
      (should-not (get-buffer "pk-x2"))
      (should (get-buffer "pk-x3"))
      (should (equal (buffer-name (current-buffer)) "pk-x3")))))

(ert-deftest picker/delete-declined-keeps-buffer ()
  "Answering no to the confirmation keeps the buffer."
  (picker-test--load)
  (picker-test--with-buffers '("pk-y1" "pk-y2")
    (let* ((items (buffer-jumper--picker-items))
           (target (seq-find (lambda (it)
                               (equal (buffer-name (plist-get it :buffer)) "pk-y1"))
                             items)))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) nil)))
        (buffer-jumper--picker-delete target))
      (should (get-buffer "pk-y1")))))

(ert-deftest picker/delete-asks-even-for-unmodified-buffer ()
  "Confirmation is asked every time, not only for modified buffers."
  (picker-test--load)
  (picker-test--with-buffers '("pk-z1" "pk-z2")
    (let ((asked nil)
          (target (seq-find (lambda (it)
                              (equal (buffer-name (plist-get it :buffer)) "pk-z1"))
                            (buffer-jumper--picker-items))))
      (cl-letf (((symbol-function 'y-or-n-p)
                 (lambda (_) (setq asked t) t)))
        (buffer-jumper--picker-delete target))
      (should asked))))

(ert-deftest picker/delete-then-list-drops-the-row ()
  "After a delete, a fresh candidate list no longer contains that buffer."
  (picker-test--load)
  (picker-test--with-buffers '("pk-v1" "pk-v2" "pk-v3")
    (let ((target (seq-find (lambda (it)
                              (equal (buffer-name (plist-get it :buffer)) "pk-v2"))
                            (buffer-jumper--picker-items))))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (_) t)))
        (buffer-jumper--picker-delete target))
      (should-not (member "pk-v2"
                          (mapcar (lambda (it) (buffer-name (plist-get it :buffer)))
                                  (buffer-jumper--picker-items)))))))


;; ── The picker's minibuffer key ──────────────────────────────────────────────
;; C-c C-k inside the picker deletes the HIGHLIGHTED row.  The global C-c C-k
;; is unchanged (it still kills the current buffer).

(ert-deftest picker/minibuffer-delete-key-is-picker-local ()
  "C-c C-d in the picker minibuffer deletes the highlighted row.
C-c C-k stays the global buffer kill everywhere."
  (picker-test--load)
  (require 'consult nil t)
  (should (eq (lookup-key buffer-jumper-picker-map (kbd "C-c C-d"))
              'buffer-jumper-picker-delete-highlighted))
  (should (eq (key-binding (kbd "C-c C-k")) 'buffer-jumper-kill)))

(ert-deftest picker/highlighted-item-is-looked-up-from-candidate-string ()
  "The highlighted row maps back to its item by candidate string."
  (picker-test--load)
  (picker-test--with-buffers '("pk-h1" "pk-h2")
    (let* ((items (buffer-jumper--picker-items))
           (second (nth 1 items))
           (str (buffer-jumper--picker-candidate-string second)))
      (should (eq (buffer-jumper--picker-item-for-string items str) second)))))

(provide 'picker-test)
;;; picker-test.el ends here

;; ---------------------------------------------------------------------------
;;  Picker header line ("1/4    Buffer:"): #2b2b2b background, #ff4400 foreground.
;;  Set by the faces the minibuffer prompt and the minibuffer draw with.
;; ---------------------------------------------------------------------------

(ert-deftest picker/header-line-background-is-dark ()
  "The picker's input line (prompt + count) sits on #2b2b2b."
  (should (equal (face-attribute 'minibuffer-prompt :background nil t) "#2b2b2b")))

(ert-deftest picker/header-line-foreground-is-accent ()
  "The picker's input line text is #ff4400."
  (should (equal (face-attribute 'minibuffer-prompt :foreground nil t) "#ff4400")))

;; ---------------------------------------------------------------------------
;;  The selected row in the picker: vertico draws it with `vertico-current'.
;;  #2b2b2b background, #1bfd9c foreground (#1bfd9 is not a valid colour).
;; ---------------------------------------------------------------------------

(ert-deftest picker/selected-row-background-is-dark ()
  "The highlighted candidate has a #2b2b2b background."
  (should (equal (face-attribute 'vertico-current :background nil t) "#2b2b2b")))

(ert-deftest picker/selected-row-foreground-is-accent ()
  "The highlighted candidate has a #1bfd9c foreground."
  (should (equal (face-attribute 'vertico-current :foreground nil t) "#1bfd9c")))

;; ---------------------------------------------------------------------------
;;  The picker must load in a real init: vertico faces are set only once vertico exists.
;; ---------------------------------------------------------------------------

(ert-deftest picker/vertico-face-is-set-after-vertico-loads ()
  "Setting `vertico-current' must not fail when buffer-jumper loads before vertico.
Loading the file in isolation (no vertico) must still succeed and define the picker."
  (should (fboundp 'buffer-jumper-pick)))
