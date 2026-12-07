;;; vai.el --- two-letter home-row jump labels -*- lexical-binding: t; -*-
;;
;; Generates a stable two-letter label for each rank, in home-row-first
;; typing-ease order.  Port of the label generator in the nvim config
;; (lua/config/mru.lua, section 3b).
;;
;; Only label generation lives here.  Callers (buffer-jumper) use these
;; functions to prefix their candidates.
;;
;; Labels:
;;   rank 1 -> "aa", rank 2 -> "ss", ...  361 two-letter labels in total.
;;   Doubles come first (aa ss dd ...), then the fan-out in row order
;;   (as ad af ...), skipping equal pairs.
;;   Past 361 the labels cycle and gain a numeric suffix (aa1, aa2, ...).

(defgroup vai nil
  "Two-letter home-row jump labels."
  :group 'convenience
  :prefix "vai-")

(defcustom vai-keys
  '("a" "s" "d" "f" "g" "j" "k" "l"    ; home row
    "w" "e" "r" "t" "y" "u" "i" "o"    ; top row
    "c" "v" "n")                        ; bottom row
  "Keys used to build labels, in typing-ease order (home row first)."
  :type '(repeat string)
  :group 'vai)

(defun vai--build-labels (keys)
  "Return the two-letter label list for KEYS: doubles, then fan-out."
  (let (doubles fanout)
    (dolist (k keys)
      (push (concat k k) doubles))
    (dolist (c1 keys)
      (dolist (c2 keys)
        (unless (equal c1 c2)
          (push (concat c1 c2) fanout))))
    (append (nreverse doubles) (nreverse fanout))))

(defvar vai-labels (vai--build-labels vai-keys)
  "The two-letter jump labels, in rank order.  361 for the default keys.")

(defun vai-label-for-rank (rank)
  "Return the label for 1-based RANK.
Past the label count, the labels cycle and gain a numeric suffix.
A nil or non-positive RANK returns \"?\"."
  (cond
   ((or (not (integerp rank)) (< rank 1)) "?")
   (t
    (let* ((count (length vai-labels))
           (cycle (/ (1- rank) count))
           (rem   (1+ (% (1- rank) count))))
      (if (zerop cycle)
          (nth (1- rem) vai-labels)
        (format "%s%d" (nth (1- rem) vai-labels) cycle))))))

;; ── Squared (encircled) glyphs ─────────────────────────────────────────────
;; Port of `encircle' in the nvim statuscolumn (lua/config/statuscolumn.lua):
;; each lowercase letter a-z becomes its MDI "alpha-<letter>-box" glyph,
;; codepoint #xF0B08 + (letter - ?a).  Non-letters pass through untouched, so
;; spaces, punctuation and multi-character labels keep their shape.
;;
;; This is a DISPLAY transform.  Match against raw ASCII labels, never against
;; the glyphs produced here.

(defconst vai-encircle-base #xF0B08
  "Codepoint of `alpha-a-box'; each following lowercase letter is one higher.")

(defun vai-encircle-char (char)
  "Return CHAR squared, or CHAR unchanged when it is not a lowercase letter.
CHAR is a one-character string."
  (if (and (= (length char) 1)
           (>= (aref char 0) ?a)
           (<= (aref char 0) ?z))
      (string (+ vai-encircle-base (- (aref char 0) ?a)))
    char))

(defun vai-encircle-string (string)
  "Return STRING with every lowercase letter replaced by its squared glyph."
  (apply #'concat
         (mapcar #'vai-encircle-char
                 (mapcar #'char-to-string (string-to-list string)))))

(provide 'vai)
;;; vai.el ends here
