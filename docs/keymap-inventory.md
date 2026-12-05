# Keymap Inventory (Phase 0)

Branch: `native-bindings`. Read-only inventory of every Evil-dependent
binding, produced before any code changes.

Columns: `file:line` | key | state/keymap | command | Evil-dependent? | native replacement

Legend: **NEEDS DESIGN** = no direct native equivalent; must be decided.

---

## keybinds.el

### Tab / buffer / motion

| line | key | state | command | Evil? | native replacement |
|---|---|---|---|---|---|
| 19 | M-h | normal insert visual | my/MRU-tabs-backward | no | keep (plain global) |
| 19 | M-l | normal insert visual | my/MRU-tabs-forward | no | keep (plain global) |
| 20 | C-u | normal insert visual | evil-scroll-up | yes | `scroll-down-command` (native C-u is universal-argument; **conflict — NEEDS DESIGN**) |
| 28 | C-e | normal insert visual motion emacs | my/dired-from-terminal | partial | plain global `C-e` **overrides native `move-end-of-line`** — NEEDS DESIGN |
| 34 | M-i | normal insert visual | consult-buffer | partial | plain global |
| 40 | L | normal visual vblock vline | evil-last-non-blank | yes | `end-of-line` (or drop) |
| 41 | H | normal visual vblock vline | evil-first-non-blank | yes | `back-to-indentation` (or drop) |
| 54 | C-a | normal visual vblock vline | my/select-whole-buffer | yes | `mark-whole-buffer` (native C-x h) — **C-a conflicts with native `move-beginning-of-line`; NEEDS DESIGN** |

### Avy / jump

| line | key | state | command | Evil? | native replacement |
|---|---|---|---|---|---|
| 104 | f | normal visual vblock vline | my/avy-goto-char-with-icon | calls evil-set-jump | replace evil-set-jump with `better-jumper-set-jump` |
| 104 | F | normal visual vblock vline | my/avy-goto-char-timer-with-icon | calls evil-set-jump | same |
| 104 | ; | normal visual vblock vline | sc-avy-goto-line | evil-set-jump | same |
| 104 | gs | normal visual vblock vline | sc-avy-goto-line | evil-set-jump | same; `g` prefix is Evil-only — **NEEDS DESIGN** |
| 110 | f | operator | my/avy-goto-char-motion | evil-define-motion | **NEEDS DESIGN** — operator-pending `df`/`cf` has no native analogue; native equivalent is `avy-goto-char` + region |
| 110 | F | operator | my/avy-goto-char-timer-motion | evil-define-motion | **NEEDS DESIGN** (same as above) |
| 81, 93 | — | — | evil-define-motion definitions | yes | delete with operator-pending support |
| 40-ish | C-i | normal visual | evil-jump-forward | yes | better-jumper forward |

### Search

| line | key | state | command | Evil? | native replacement |
|---|---|---|---|---|---|
| 165 | s | normal visual vblock vline | my/consult-line-with-jump | evil-set-jump, evil-regexp-search | `consult-line` + `better-jumper`; drop evil-regexp-search |
| 165 | S | normal visual vblock vline | my/consult-ripgrep-with-jump | evil-set-jump, evil-regexp-search | `consult-ripgrep` + `better-jumper`; drop evil-regexp-search |
| — | n | motion (evil-motion-state-map) | my/evil-search-next-and-center | evil-search-next | `isearch-repeat-forward` + `recenter` |
| — | N | motion (evil-motion-state-map) | my/evil-search-previous-and-center | evil-search-previous | `isearch-repeat-backward` + `recenter` |

### Global / override (already native-compatible)

| line | key | state | command | Evil? | native replacement |
|---|---|---|---|---|---|
| 416 | M-t | override | my/ghostel-new-dispatch | no | keep |
| 416 | M-r | override | consult-recent-file | no | keep |
| 416 | M-k | override | kill-current-buffer | no | keep |
| 416 | M-z | override | my/zoxide-travel-dispatch | no | keep |
| 416 | M-w | override | my/smart-other-window | no | keep |
| 416 | M-W | override | my/smart-close-window | no | keep |
| 508 | M-e | override | my/broot-default-directory | no | keep |
| 512 | C-c p | LaTeX-mode-map | my/latexmk-pvc-start | no | keep (**C-c collision check: see below**) |

### Pi-coding-agent (mode-scoped)

| line | key | state | command | Evil? | native replacement |
|---|---|---|---|---|---|
| 397 | M-RET | emacs | pi-coding-agent-send | no | keep |
| 397 | S-RET | emacs | pi-coding-agent-send | no | keep |
| 401 | C-c C-c | normal insert emacs | pi-coding-agent-send | partial | keep as mode-map binding (no state needed) |
| 401 | C-c C-s | normal insert emacs | pi-coding-agent-queue-steering | partial | keep |
| 401 | C-c C-k | normal insert emacs | pi-coding-agent-abort | partial | keep |
| 401 | C-c C-p | normal insert emacs | pi-coding-agent-menu | partial | keep — **COLLIDES with `global-set-key C-c C-p find-file` (line 130)** |
| 401 | C-c C-r | normal insert emacs | pi-coding-agent-resume-session | partial | keep |
| 410 | q | normal | pi-coding-agent-quit | yes | plain mode-map `q` (no state) |

### Ghostel / Evil-ghostel

| line | key | state | command | Evil? | native replacement |
|---|---|---|---|---|---|
| 439 | ? | normal (evil-ghostel-mode-map) | — | yes | delete (evil-ghostel removed) |
| 418 | ESC routing | — | evil-ghostel--escape-mode | yes | delete |

### Global set-key (already native)

| line | key | command | Evil? | note |
|---|---|---|---|---|
| 130 | C-c C-p | find-file | no | **COLLIDES with pi-coding-agent C-c C-p (line 401)** |
| 133 | C-c C-m | my/ghostel-compose | no | keep; check against leader |

### Leader (general `leader`, currently `C-SPC` prefix)

The leader block (around line 300+ in keybinds.el, defined via `(leader ...)`)
uses `SPC`-style chords. Migrating the leader prefix from `C-SPC` to `C-c`
means **every leader binding is re-namespaced under `C-c`**.

Leader groups and their native targets:

| group | sample bindings | Evil-dependent? | native target |
|---|---|---|---|
| f (file) | f f, f r, f s, f o | no | keep |
| k / b (buffer) | k k, b n, b p | no | keep |
| tab | h, l (centaur-tabs) | no | keep |
| w (window) | w v/s/d/h/j/k/l | **yes** (evil-window-*) | `split-window-*`, `delete-window`, `windmove-*` |
| p (project) | p p/f/g/b | no | keep |
| p i (pi) | p i i/f/t/s/m | no | keep |
| s (search) | s s, s g, s r | no | keep (consult) |
| g (git) | g g/d/l/c/p/f/b, g [ ], | no | keep (magit, diff-hl) |
| t (toggle) | t l/w/p/e | no | keep |
| d (describe) | d f/v/k/m | no | keep |
| e (eglot) | e a/r/f | no | keep |
| n (org) | n c, n a | no | keep |

---

## C-c collision audit (risk for the leader move)

The leader moves to `C-c`. Current `C-c` usages that will collide or need
namespacing:

1. `C-c C-p` — **double-bound**: `pi-coding-agent-menu` (pi input map) AND
   `find-file` (global, line 130). Must resolve before the leader lands.
2. `C-c C-c`, `C-c C-k`, `C-c C-s`, `C-c C-r` — pi-coding-agent input-mode
   bindings. These are mode-local, so they do not collide with a global
   leader, but the leader's `C-c` sub-keys must avoid them.
3. `C-c C-m` — `my/ghostel-compose` (global). Collides with any leader
   sub-key `C-c m`? No — `C-c C-m` ≠ `C-c m`, but confirm when designing.
4. `C-c p` — LaTeX live preview (LaTeX-mode-map). Mode-local; fine as long as
   the leader does not claim `C-c p` globally. **The leader's `p` group
   (project) would be `C-c p` — direct collision in LaTeX buffers.** NEEDS DESIGN.

## Leader-vs-native conflicts to decide

- `C-e` (dired-from-terminal) overrides native `move-end-of-line` in every state.
- `C-a` (select whole buffer) overrides native `move-beginning-of-line`.
- `C-u` (scroll up) conflicts with native `universal-argument`.
- `f` / `F` / `;` (avy jump) overrides native `self-insert` for those letters
  in the non-insert states; once Evil is removed these letters must become
  insert-only, so avy jumps need a non-letter key. **NEEDS DESIGN.**
- `s` / `S` (consult search) and `n` / `N` similarly collide with self-insert
  once modal states are gone. **NEEDS DESIGN.**
- `H` / `L` (line start/end) are not native bindings; drop or rebind.

Every `NEEDS DESIGN` row is a decision the user must make, because removing
Evil removes the modal layer that currently makes single letters safe as
commands.

---

## Summary of NEEDS DESIGN items

1. Single-letter command keys (`f F ; s S n N H L`) — no modal layer means
   these must move to non-printing keys or a prefix.
2. Operator-pending motions (`df`, `cf`, `dF`, `yF`) — no native analogue.
3. `C-u` / `C-a` / `C-e` — native meanings are load-bearing.
4. `C-c p` collision between leader `p` (project) and LaTeX live preview.
5. `C-c C-p` double-binding (pi menu vs find-file).
6. Leader sub-key assignment under `C-c` (all groups).

**Scope note:** the pi-coding-agent integration (`pi.el`, `p i *`, `t p`,
and all `pi-coding-agent-*` mode-map bindings) is also being removed entirely.
Those rows are deletions, not migrations.

**Scope note:** `grease` and `dirvish` are being removed entirely, not
ported. Bindings that exist only for them (grease `evil-define-key`,
`dirvish-mode-map`, `grease-toggle` advice in ghostfire.el, `C-c f` dirvish
entry) are marked for deletion, not migration.

Status: Phase 0 inventory for keybinds.el is complete. Package-level
inventory (grease, dirvish, ghostfire, broot, theme, doom-modeline,
evil-cursor, neoscroll, jumpring) is NOT yet done; the subagent attempt
failed with an environment error (EACCES on /run/media) and was not retried.

---

# Package-level inventory (Phase 0, part 2)

Completed with direct `rg` passes (subagent runtime was unavailable).

## DELETE outright (per scope decisions)

| file | reason |
|---|---|
| `grease.el` | grease removed. `my/ghostel-new-from-grease` and grease-toggle advice in `ghostel/ghostfire.el:294-357` go with it. |
| `dirvish/dirvish.el` | dirvish removed. `C-c f` binding and `?` dispatch go with it. |
| `dired.el` (Evil block only) | the `general-def 'normal dired-mode-map` block (lines 65-80) is Evil-only; the rest of dired.el (xdg-open, up-directory helpers) is reviewed in part 3 below. |
| `pi.el` | pi removed. |
| `evil-config.el` | evil-surround (replaced by surround.el). |
| `evil-cursor.el` | per-state Evil cursor. |

## Modify (Evil coupling to remove)

| file | lines | Evil construct | action |
|---|---|---|---|
| `ghostel/ghostfire.el` | 12, 15 | header docs mention evil-ghostel | update comment |
| `ghostel/ghostfire.el` | 76-82 | `use-package evil-ghostel` | delete block |
| `ghostel/ghostfire.el` | 669-715 | `evil-visual-state-p`, `evil-insert-state`, `evil-normal-state` in compose buffer | replace with native region check; drop state calls |
| `broot/broot.el` | 54-55, 83-85, 113-136 | `evil-ghostel--escape-mode`, `my/broot--route-escape-to-terminal` | delete the whole ESC-routing section and the `broot-mode-hook` hookup |
| `theme.el` | 101-107 | `evil-ex-*`, `evil-search-highlight-persist-highlight` faces | delete; keep isearch/lazy-highlight faces |
| `theme.el` | 269-280 | dired/dirvish faces | remove dirvish face comments/entries |
| `doom-modeline.el` | 30-34 | `doom-modeline-evil-*-state` faces | delete |
| `doom-modeline.el` | 147-157 | `my-evil` segment in modeline list | remove segment from modeline layout |
| `neoscroll.el` | 8, 132, 157, 168-171 | `(featurep 'evil)` branches | remove branches; keep native scroll path |
| `neoscroll.el` | 224-257 | `neoscroll--setup-evil-integration` / `--remove-evil-integration` | delete both; `neoscroll-setup` mode function calls simplify |
| `jumpring.el` | whole file | rewrites `evil--jumps-*` internals | **delete file**; replace with `better-jumper` (see PLAN.md Phase 2) |
| `statuscolumn.el` | 119-152, 179-200, 271-290, 429, 459, 547-549 | `evil-set-marker`/`evil-get-marker`/`evil-del-marker` advice, `evil-set-jump`, ex-search regex, `evil-set-command-property` | rewrite mark store per PLAN Phase 1 (global registers); replace jumps with `better-jumper-set-jump`; delete search counter (per decision 6) |
| `keybinds.el` | 19-170 | all `general-def` with states, `evil-define-motion`, `evil-goto-*`, `evil-visual-line`, `evil-search-*`, `evil-window-*` | see the table above in this file (part 1) |
| `keybinds.el` | 348-411 | pi bindings | delete (pi removal) |
| `keybinds.el` | 439 | `evil-define-key 'normal evil-ghostel-mode-map` | delete |
| `keybinds.el` | 130 | `C-c C-p` find-file | keep only if the leader doesn't reclaim it |
| `keybinds.el` | 238-239 | `my/diagnose-c-a` reads `evil-*-state-map` | delete function |
| `init.el` | 8, 55, 110-152 | evil-mode, evil-collection, evil section header, initial-state | delete section 3; update header and scratch message |
| `init.el` | 155-160 | `evil-cursor.el` load | delete |
| `init.el` | 218-222 | `evil-config.el` load | delete |
| `init.el` | 225-257 | general leader `SPC` definer, which-key | **re-point leader to `C-c`**; keep general and which-key (both are non-evil) |
| `init.el` | 306, 389 | comments about evil-collection key handling | delete comments |
| `init.el` | 450-452 | grease + dirvish load lines | delete |
| `init.el` | 452 | dirvish load | delete |
| `init.el` | 465 | pi load | delete |
| `init.el` | 473 | comment "depends on evil" | update |
| `custom.el` | 5-9 | `package-selected-packages`: `evil-collection`, `pi-coding-agent` | remove both; add `surround`, `better-jumper` once used |
| `statuscolumn.el` | throughout | Evil marks + jumps + search | rewrite per Phase 1 |

## Keep (non-Evil, already native)

`general` (leader infrastructure, retargeted to `C-c`), `which-key`,
`consult`, `embark`, `vertico`, `orderless`, `marginalia`, `magit`,
`diff-hl`, `avy` (after removing operator-pending motions), `ghostel`
(minus evil-ghostel), `kkp`, `doom-modeline` (minus evil segment),
`MRU-tabs.el`, `consult-buffer.el`, `embark.el`, `dired.el` (non-Evil
helpers), `zoxide` integration in `ghostfire.el`.

## Blockers / needs decision before code

1. **`dired.el` Evil block** is the only place `s`, `S`, `;` are rebound in
   dired-mode; these need new keys (same question as keybinds.el single
   letters).
2. **`statuscolumn.el`** is the largest rewrite: marks, jumps, and search
   counter all depend on Evil internals. Phase 1 must land before the
   statuscolumn can be cleanly de-Evil'd.
3. **`jumpring.el` deletion** depends on `better-jumper` being installed
   and wired to `C-o`/`C-i`. `C-o`/`C-i` have no native binding in plain
   Emacs beyond `better-jumper`/`xref`, so this must be installed in the
   same step.
4. **`evil-ghostel` removal** changes the ESC story for every terminal.
   Native ghostel sends ESC to the terminal; confirm that's acceptable for
   all terminal workflows before deleting the routing code.

## Package list changes (custom.el)

Remove: `evil-collection`, `pi-coding-agent`, `evil`, `evil-surround`,
`evil-ghostel`, `dirvish`.
Add (pending decisions): `surround` (surround.el), `better-jumper`.
Keep: `general`, `which-key`, `consult`, `embark`, `embark-consult`,
`vertico`, `orderless`, `marginalia`, `magit`, `diff-hl`, `avy`,
`ghostel`, `kkp`, `doom-modeline`.

Inventory status: **complete**. Next step per your instruction is to remove
the packages from the branch.

---

# C-c prefix audit (verified against the live daemon)

Method: probed `lookup-key global-map` and `key-binding` in the running daemon,
across all live major modes. Probe scripts are in /tmp (probe-cc.el, probe3.el).

## Live C-c bindings (global map)

| key | bound to | source |
|---|---|---|
| C-c C-m | my/ghostel-compose | ghostel/ghostfire.el via keybinds.el:133 |
| C-c C-p | find-file | keybinds.el:130 |

## Verified free in the global map (daemon)

C-c p, C-c C-c, C-c C-k, C-c C-s, C-c C-r, C-c ., C-c s, C-c f, C-c b.

Note: C-c C-c/C-k/C-s/C-r were pi bindings and are free only because pi
was removed.

## Conflicts to raise to the user (NOT resolved here)

1. **C-c p** — bound in LaTeX-mode-map (keybinds.el:~512, live-preview
   my/latexmk-pvc-start). AUCTeX loads on demand, so it is not bound in the
   daemon until a .tex buffer opens. Any leader group `p` placed at `C-c p`
   collides with it inside LaTeX buffers.
2. **C-c C-p** — bound to find-file globally. Was also pi-menu; the pi
   binding is gone, so find-file now owns it.
3. **C-c C-m** — bound to my/ghostel-compose globally. Keep or move.

Status: awaiting user sign-off on every binding moved into C-c.

## Decisions recorded

- **LaTeX live preview: C-c p -> C-c l.** Moved in keybinds.el (LaTeX-mode-map).
  Rationale: frees C-c p for the project leader group. C-c l was verified free
  in the live daemon and in the repo before moving.
- **Bare-letter editing/navigation keys (f F ; s S n N, etc.):** user approved
  keeping these as-is (no move to C-c).
- **Global tab/buffer keys (M-h M-l M-i M-r M-k):** stay as native M- chords.
  Not moved to C-c. Listed for confirmation: M-h/M-l tab nav, M-i consult-buffer,
  M-r consult-recent-file, M-k kill-current-buffer.
- **C-c C-p (find-file) and C-c C-m (ghostel-compose):** still pending decision.

## Chorded C-c moves (applied)

Form: `C-c C-<letter>` as requested. Previously M- chords that shadowed
native Emacs commands.

| was | now | command | verified |
|---|---|---|---|
| M-h | C-c C-h | my/MRU-tabs-backward | Evil state map (verify after Evil removal) |
| M-l | C-c C-n | my/MRU-tabs-forward | Evil state map (verify after Evil removal) |
| M-i | C-c C-i | consult-buffer | Evil state map (verify after Evil removal) |
| M-t | C-c C-t | my/ghostel-new-dispatch | OK |
| M-r | C-c C-r | consult-recent-file | OK |
| M-k | C-c C-k | kill-current-buffer | OK |
| M-z | C-c C-z | my/zoxide-travel-dispatch | OK |
| M-w | C-c C-w | my/smart-other-window | OK |
| M-e | C-c C-e | my/broot-default-directory | OK |
| M-W | C-c C-q | my/smart-close-window | OK (user chose C-c C-q) |

Ghostel terminal pass-through list (ghostel/ghostfire.el) updated to the new
keys so the terminal does not swallow them.

**Resolved:** close-window is `C-c C-q` (user decision). `C-c C-q` is
free in the global and override maps; the only conflict is `magit-blame-quit`
inside `magit-blame-mode` buffers, which shadows it there only.
