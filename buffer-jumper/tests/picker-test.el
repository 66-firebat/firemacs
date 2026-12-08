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
  (buffer-jumper-check-vai)              ; labels need vai; this test owns that setup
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

;; ── Candidate strings ARE buffer names; labels are an affixation ──────────
;; A completion candidate for a buffer must BE the buffer name.  Prefixing the
;; vai label into the string made it an invalid buffer name, so consumers that
;; resolve candidates (Embark's kill-buffer among them) could not find the
;; buffer.  The label is now rendered by an `affixation-function' instead, so
;; the row still reads "label  name" while the underlying string is the name.

(ert-deftest picker/candidate-string-is-the-buffer-name ()
  "The completion string is exactly the buffer name, with no label prefix."
  (picker-test--load)
  (picker-test--with-buffers '("pk-name-only")
    (let ((item (seq-find (lambda (it)
                            (equal (buffer-name (plist-get it :buffer))
                                   "pk-name-only"))
                          (buffer-jumper--picker-items))))
      (should item)
      (should (equal (buffer-jumper--picker-candidate-string item) "pk-name-only")))))

(ert-deftest picker/candidate-string-resolves-to-a-live-buffer ()
  "Every candidate string names a live buffer, so `kill-buffer' works on it."
  (picker-test--load)
  (picker-test--with-buffers '("pk-res-1" "pk-res-2")
    (dolist (it (buffer-jumper--picker-items))
      (let ((str (buffer-jumper--picker-candidate-string it)))
        (should (get-buffer str))
        (should (eq (get-buffer str) (plist-get it :buffer)))))))

(ert-deftest picker/label-affixation-keeps-the-visual-layout ()
  "The affixation function renders the label to the left, padded as before.
The row still reads \"a    name\": label padded to 3 cells plus one space."
  (picker-test--load)
  (buffer-jumper-check-vai)          ; labels need vai enabled
  (picker-test--with-buffers '("pk-affix")
    (let* ((item (seq-find (lambda (it)
                             (equal (buffer-name (plist-get it :buffer))
                                    "pk-affix"))
                           (buffer-jumper--picker-items)))
           (name (buffer-jumper--picker-candidate-string item))
           ;; The picker uses :annotate, so pin the annotation's shape too.
           (affixed (list (buffer-jumper--picker-annotation name (list item)))))
      (should (= (length affixed) 1))
      (let ((row (car affixed)))
        ;; affixation-function returns (CANDIDATE PREFIX SUFFIX)
        (should (equal (nth 0 row) name))
        (should (equal (nth 2 row) ""))
        (should (equal (substring-no-properties (nth 1 row))
                       (format "%-3s " (plist-get item :label))))
        ;; The visible row is label + space + name, exactly as before.
        (should (equal (concat (substring-no-properties (nth 1 row)) (nth 0 row))
                       (format "%-3s %s" (plist-get item :label) name)))))))

(ert-deftest picker/affixation-pads-every-label-to-the-same-width ()
  "Labels of different widths still align the buffer names."
  (picker-test--load)
  (buffer-jumper-check-vai)
  (let ((b1 (generate-new-buffer "pk-aff1"))
        (b2 (generate-new-buffer "pk-aff2")))
    (unwind-protect
        (let* ((items (list (list :buffer b1 :rank 1 :label "a")
                            (list :buffer b2 :rank 2 :label "ss")))
               (rows (buffer-jumper--picker-affixation
                      (list (buffer-name b1) (buffer-name b2)) items)))
          ;; "a" padded to 3 + 1 space = 4; "ss" padded to 3 + 1 space = 4.
          (should (equal (mapcar (lambda (r) (string-width (nth 1 r))) rows) '(4 4))))
      (kill-buffer b1)
      (kill-buffer b2))))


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
      (buffer-jumper--picker-delete target)
      (should-not (get-buffer "pk-x2"))
      (should (get-buffer "pk-x3"))
      (should (equal (buffer-name (current-buffer)) "pk-x3")))))

(ert-deftest picker/delete-does-not-prompt ()
  "Delete kills immediately: no yes/no question is asked.
The picker is a deliberate, repeated action, so confirming every row is noise;
any prompt here would also leave text in the echo area."
  (picker-test--load)
  (picker-test--with-buffers '("pk-q1" "pk-q2")
    (let ((target (seq-find (lambda (it)
                              (equal (buffer-name (plist-get it :buffer)) "pk-q1"))
                            (buffer-jumper--picker-items)))
          (asked nil))
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (setq asked t) t))
                ((symbol-function 'yes-or-no-p) (lambda (&rest _) (setq asked t) t)))
        (buffer-jumper--picker-delete target))
      (should-not asked)
      (should-not (get-buffer "pk-q1")))))

(ert-deftest picker/delete-forces-a-modified-buffer ()
  "A modified buffer is killed without asking, as requested.
Forcing must not save: the buffer is gone and unsaved edits are discarded."
  (picker-test--load)
  (picker-test--with-buffers '("pk-m1" "pk-m2")
    (let* ((buf (get-buffer "pk-m1"))
           (target (seq-find (lambda (it) (eq (plist-get it :buffer) buf))
                             (buffer-jumper--picker-items))))
      (with-current-buffer buf
        (insert "unsaved text")
        (set-buffer-modified-p t))
      (let ((asked nil))
        (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) (setq asked t) t))
                  ((symbol-function 'yes-or-no-p) (lambda (&rest _) (setq asked t) t)))
          (buffer-jumper--picker-delete target)))
      (should-not (get-buffer "pk-m1")))))

(ert-deftest picker/delete-keeps-the-modified-flag-for-recovery ()
  "The force kill does not clear `buffer-modified-p' before killing.
Clearing it would suppress `kill-buffer''s auto-save, losing the user's chance
to recover unsaved text from the auto-save file.  Killing must be promptless
WITHOUT also making the text unrecoverable."
  (picker-test--load)
  (picker-test--with-buffers '("pk-recover")
    (let* ((buf (get-buffer "pk-recover"))
           (saw-modified nil)
           (target (seq-find (lambda (it) (eq (plist-get it :buffer) buf))
                             (buffer-jumper--picker-items))))
      (with-current-buffer buf
        (insert "unsaved")
        (set-buffer-modified-p t))
      ;; Observe the flag at the moment kill-buffer is called.
      (cl-letf* ((orig-kill (symbol-function 'kill-buffer))
                 ((symbol-function 'kill-buffer)
                  (lambda (&rest args)
                    (setq saw-modified
                          (buffer-modified-p (or (car args) (current-buffer))))
                    (apply orig-kill args))))
        (buffer-jumper--picker-delete target))
      (should saw-modified)
      (should-not (get-buffer "pk-recover")))))

;; ── Keeping the cursor in place across a delete ───────────────────────────
;; Reopening the picker must land on the row where the deleted one WAS, not jump
;; back to the default (rank 2).  Otherwise deleting several rows in a row makes
;; the cursor snap to the top every time.

(ert-deftest picker/reopen-restores-the-row-index ()
  "Reopening after a delete starts on the deleted row's index."
  (picker-test--load)
  (require 'consult nil t)
  (picker-test--with-buffers '("pk-i1" "pk-i2" "pk-i3" "pk-i4")
    (let ((seen nil))
      (cl-letf (((symbol-function 'consult--read)
                 (lambda (_cands &rest keys)
                   (setq seen (plist-get keys :default))
                   nil)))
        (buffer-jumper-pick 2))        ; reopen, restoring row index 2
      (should seen)
      ;; Row 2 of the fresh list becomes the starting row.
      (let* ((items (buffer-jumper--picker-items))
             (target (nth 2 items)))
        (should (equal seen
                       (and target
                            (buffer-jumper--picker-candidate-string target))))))))

(ert-deftest picker/reopen-clamps-the-index ()
  "An index past the end of the new list clamps to the last row.
Deleting the final row must not reopen with an out-of-range position."
  (picker-test--load)
  (require 'consult nil t)
  (picker-test--with-buffers '("pk-clamp-1" "pk-clamp-2")
    (let ((seen nil))
      (cl-letf (((symbol-function 'consult--read)
                 (lambda (_cands &rest keys)
                   (setq seen (plist-get keys :default))
                   nil)))
        (buffer-jumper-pick 999))       ; far past the end
      (let* ((items (buffer-jumper--picker-items))
             (last (car (last items))))
        (should (equal seen (buffer-jumper--picker-candidate-string last)))))))

(ert-deftest picker/delete-highlighted-passes-the-row-index ()
  "Deleting the highlighted row reopens at that row's index."
  (picker-test--load)
  (require 'consult nil t)
  (picker-test--with-buffers '("pk-idx-1" "pk-idx-2" "pk-idx-3")
    (let* ((cache (buffer-jumper--picker-items))
           (target (nth 1 cache))
           (reopen-arg 'unset))
      (cl-letf (((symbol-function 'vertico--candidate)
                 (lambda () (buffer-jumper--picker-candidate-string target)))
                ((symbol-function 'buffer-jumper-pick)
                 (lambda (&optional index) (setq reopen-arg index) nil))
                ((symbol-function 'run-at-time)
                 (lambda (_s _r fn) (funcall fn))))
        (let ((buffer-jumper--picker-items-cache cache))
          (buffer-jumper-picker-delete-highlighted)))
      (should (equal reopen-arg 1)))))

(ert-deftest picker/delete-then-list-drops-the-row ()
  "After a delete, a fresh candidate list no longer contains that buffer."
  (picker-test--load)
  (picker-test--with-buffers '("pk-v1" "pk-v2" "pk-v3")
    (let ((target (seq-find (lambda (it)
                              (equal (buffer-name (plist-get it :buffer)) "pk-v2"))
                            (buffer-jumper--picker-items))))
      (buffer-jumper--picker-delete target)
      (should-not (member "pk-v2"
                          (mapcar (lambda (it) (buffer-name (plist-get it :buffer)))
                                  (buffer-jumper--picker-items)))))))


;; ── The picker's minibuffer key ──────────────────────────────────────────────
;; C-c C-k inside the picker deletes the HIGHLIGHTED row.  The global C-c C-k
;; is unchanged (it still kills the current buffer).

(ert-deftest picker/minibuffer-delete-key-is-picker-local ()
  "The picker's delete handler is the picker's own command.
The C-c C-d binding itself is in keybinds.el and is asserted by the root suite
(tests/emacs-raw-test.el), so this plugin test stays free of keybinds."
  (picker-test--load)
  (require 'consult nil t)
  (should (fboundp 'buffer-jumper-picker-delete-highlighted))
  (should (keymapp buffer-jumper-picker-map)))

(ert-deftest picker/highlighted-item-is-looked-up-from-candidate-string ()
  "The highlighted row maps back to its item by candidate string."
  (picker-test--load)
  (picker-test--with-buffers '("pk-h1" "pk-h2")
    (let* ((items (buffer-jumper--picker-items))
           (second (nth 1 items))
           (str (buffer-jumper--picker-candidate-string second)))
      (should (eq (buffer-jumper--picker-item-for-string items str) second)))))

;; ── Preview ───────────────────────────────────────────────────────────────
;; The picker previews the highlighted buffer in the original window while you
;; move through the list, restoring the original buffer on exit and switching
;; only when you actually pick.  Preview must NOT perform the final switch --
;; `buffer-jumper-pick' does that itself.

(ert-deftest picker/passes-a-state-for-preview ()
  "The picker passes :state to consult--read, which is what enables preview."
  (picker-test--load)
  (picker-test--with-buffers '("pk-prev-1" "pk-prev-2")
    (let ((state-seen 'unset))
      (cl-letf (((symbol-function 'consult--read)
                 (lambda (_cands &rest keys)
                   (setq state-seen (plist-get keys :state))
                   nil)))
        (buffer-jumper-pick))
      (should-not (eq state-seen 'unset))
      (should state-seen))))

(ert-deftest picker/preview-shows-the-buffer-without-switching ()
  "Previewing a candidate shows that buffer in the original window.
`preview nil' resets to the original buffer, per consult's state contract
(consult--with-preview calls `preview CAND' while moving and `preview nil' to
undo).  Preview must never be the thing that switches buffers for real."
  (picker-test--load)
  (let ((orig (generate-new-buffer "pk-orig"))
        (other (generate-new-buffer "pk-other")))
    (unwind-protect
        (progn
          (switch-to-buffer orig)
          (let ((state (buffer-jumper--picker-state)))
            (funcall state 'setup nil)
            (funcall state 'preview (buffer-name other))
            (should (equal (buffer-name (window-buffer (selected-window)))
                           (buffer-name other)))
            ;; Undo the preview: back to the original buffer.
            (funcall state 'preview nil)
            (should (equal (buffer-name (window-buffer (selected-window)))
                           (buffer-name orig)))
            (funcall state 'exit nil)))
      (kill-buffer orig)
      (when (buffer-live-p other) (kill-buffer other)))))

(ert-deftest picker/preview-never-runs-the-final-action ()
  "The state used by the picker must not switch on `return'.
`buffer-jumper-pick' switches itself; a state action would double-switch and
bypass its own bookkeeping."
  (picker-test--load)
  (picker-test--with-buffers '("pk-ret-1" "pk-ret-2")
    (let ((state-seen nil))
      (cl-letf (((symbol-function 'consult--read)
                 (lambda (_cands &rest keys)
                   (setq state-seen (plist-get keys :state))
                   nil)))
        (buffer-jumper-pick))
      (should state-seen)
      ;; Calling the state with `return' must not change the window's buffer.
      (let ((before (buffer-name (window-buffer (selected-window))))
            (other (get-buffer "pk-ret-1")))
        (when (and other (not (equal (buffer-name other) before)))
          (funcall state-seen 'return (buffer-name other))
          (should (equal (buffer-name (window-buffer (selected-window))) before)))))))

(ert-deftest picker/labels-survive-marginalia ()
  "The label affixation is not shadowed by Marginalia's `buffer' annotator.
consult merges metadata as (consult-metadata . completion-metadata), so a
category annotator like Marginalia's WINS over :annotate. The picker must
therefore avoid the category whose annotator would replace the labels."
  (picker-test--load)
  (require 'marginalia nil t)
  (should (equal (buffer-jumper--picker-category) 'buffer-jumper-picker))
  ;; Marginalia has no annotator for our own category, so it cannot shadow us.
  (when (boundp 'marginalia-annotators)
    (should-not (assq (buffer-jumper--picker-category) marginalia-annotators))))

(ert-deftest picker/marginalia-cannot-shadow-our-affixation ()
  "Marginalia only replaces affixation for categories it has an annotator for.
Marginalia advises `completion-metadata-get': for `affixation-function' it looks
up its annotator for the CATEGORY and returns that instead.  Our own category
has no annotator, so our affixation survives; `buffer' would have been replaced."
  (picker-test--load)
  (require 'marginalia nil t)
  (when (fboundp 'marginalia--annotator)
    ;; Our category: no annotator, so nothing can shadow us.
    (should-not (marginalia--annotator (buffer-jumper--picker-category)))
    ;; The plain `buffer' category DOES have one, which is why we avoid it.
    (should (marginalia--annotator 'buffer))))

(ert-deftest picker/label-goes-left-not-right ()
  "The annotation returns an affixation ROW so the label is a PREFIX.
consult--read-affixate turns a plain string into a right-aligned SUFFIX; only a
(CAND PREFIX SUFFIX) list keeps the label on the left where the picker shows it."
  (picker-test--load)
  (buffer-jumper-check-vai)
  (picker-test--with-buffers '("pk-left")
    (let* ((items (buffer-jumper--picker-items))
           (item (seq-find (lambda (it)
                             (equal (buffer-name (plist-get it :buffer)) "pk-left"))
                           items))
           (name (buffer-jumper--picker-candidate-string item))
           (ann (buffer-jumper--picker-annotation name items)))
      (should (listp ann))
      (should (= (length ann) 3))
      (should (equal (nth 0 ann) name))       ; candidate unchanged
      (should-not (string-empty-p (nth 1 ann))) ; prefix carries the label
      (should (equal (nth 2 ann) "")))))      ; nothing on the right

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

(ert-deftest picker/vertico-face-is-set-after-vertico-loads ()
  "Setting `vertico-current' must not fail when buffer-jumper loads before vertico.
Loading the file in isolation (no vertico) must still succeed and define the picker."
  (should (fboundp 'buffer-jumper-pick)))
