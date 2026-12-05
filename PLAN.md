# Plan: Convert Firemacs from Evil to Native Emacs Bindings

Branch: `native-bindings`

Goal: remove Evil (and evil-collection, evil-surround, evil-ghostel) entirely,
and run on plain Emacs keymaps. No feature flag — this branch is a full
conversion.

---

## 0. Ground truth: what Evil is doing today

Evil is referenced in ~20 files. Counted by relevance to the conversion:

| File | Evil refs | Nature of dependency |
|---|---|---|
| `grease.el` | 61 | `evil-define-key`, `evil-leader`, `evil-ex-define-cmd`, visual-type logic |
| `statuscolumn.el` | 50 | Evil **marks** (`evil-set-marker`/`evil-get-marker`), Evil **jumplist** (`evil-set-jump`), Evil **visual state**, Evil **ex-search** pattern |
| `keybinds.el` | 38 | `general-def` per state (`normal`/`insert`/`visual`/`motion`/`operator`), `evil-window-*`, `evil-search-*`, `evil-define-motion` |
| `init.el` | 33 | `evil-mode`, `evil-collection-init`, `evil-set-initial-state` |
| `neoscroll.el` | 32 | Evil motion / scroll integration |
| `jumpring.el` | 30 | Rewrites Evil's jumplist internals (`evil--jumps-*`, `evil-jumps-struct`) |
| `evil-config.el` | 24 | `evil-surround` (`ys` `cs` `ds`, visual `Y` / `C-y`) |
| `evil-cursor.el` | 14 | Per-state terminal cursor colors |
| `ghostfire.el` | 15 | Insert/normal-state checks, `evil-ghostel` ESC routing |
| `broot.el` | 15 | `evil-ghostel--escape-mode`, insert-state assumptions |
| `theme.el` | 5 | Evil ex-substitute / search highlight faces |
| `doom-modeline.el` | 10 | Evil state indicator in modeline |
| `dired.el`, `dirvish/dirvish.el`, `custom.el` | 1–4 each | Minor |

Two important structural facts:

1. **Evil's "marks" and "jumplist" are the foundation of the statuscolumn label system.**
   `statuscolumn.el` does not own its marks — it *reads* Evil's register
   (`evil-get-marker`) and *advises* `evil-set-marker` to track recency.
2. **`jumpring.el` replaces Evil's jumplist internals wholesale**, so any
   "C-o / C-i" behavior is currently Evil-owned and must be re-derived.

---

## 1. Phase 0 — Inventory and safety net (no behavior change)

Goal: know exactly what is wired before cutting anything.

- [ ] Enumerate every keybinding that is state-scoped (`normal`, `visual`,
      `insert`, `motion`, `operator`) across `keybinds.el`, `grease.el`,
      `dired.el`, `dirvish`, `ghostfire.el`, `broot.el`, `pi-coding-agent`
      config, and `init.el`. Produce `docs/keymap-inventory.md`:
      key → state → command → file → native equivalent (or "needs design").
- [ ] Enumerate every Evil *command* called directly (`evil-*` symbols) and
      map each to a native replacement or a deletion.
- [ ] Capture a **golden reference**: a list of the user's most-used
      workflows (open file, search, jump, surround, grease edit, terminal
      cd, broot, etc.) to re-verify at the end.
- [ ] Confirm which packages Evil currently pulls in transitively
      (`evil-collection` modes list, `evil-surround`, `evil-ghostel`).

Exit criteria: the inventory file exists and every `evil-*` reference in the
repo is accounted for.

---

## 2. Phase 1 — Statuscolumn marks: the hard research item

This is the phase you flagged. Neovim's signcolumn/`'marks` model does not
exist natively in Emacs, so this needs a deliberate design, not a port.

### 2.1 What the current system actually does

- Labels `a-z`, then punctuation, are painted into `line-prefix` overlays
  for every visible line (`sc--init`, full rebuild on every post-command).
- A "mark" glyph (the Evil mark char `a-zA-Z`) is overlaid on a line when
  an Evil mark points into it (`sc--build-mark-map`).
- Recency is tracked by advising `evil-set-marker` / `evil-del-marker`
  (`sc--recent-marks`, capped at 50).
- The current line gets a different prefix (search counter, slice icon,
  `󰠠` during jump).

### 2.2 Native Emacs equivalents — what exists

| Neovim concept | Native Emacs equivalent | Notes |
|---|---|---|
| Lowercase marks `a-z` (per buffer) | **Registers** (`point-to-register`, `jump-to-register`) | Single-char, `C-x r SPC` / `C-x r j`. Global, not per-buffer keyed. Stores `(file . pos)` for file buffers. |
| Uppercase marks `A-Z` (global) | **Registers** with file-backed positions, or **bookmarks** (`bookmark-set`) | Bookmarks persist to `bookmark-default-file`. |
| `'marks` / `:marks` listing | `(list-registers)`, `(bookmark-bmenu-list)` | Read-only enumeration, usable to build the map. |
| Jumplist (`C-o`/`C-i`) | `better-jumper` package, or built-in `xref` marker ring, or native `mark-ring` / `global-mark-ring` | Native `global-mark-ring` is the closest built-in analogue. |
| Recency of marks | No built-in; must track (as today) via advice on `point-to-register` / `set-register` | Keep the existing advice pattern. |
| Signcolumn glyphs | Fringe bitmaps (`define-fringe-bitmap`) or `line-prefix`/`margin` overlays | Current code already uses `line-prefix` overlays — keep it. |

### 2.3 Design decisions to make (must answer before coding)

1. **Source of truth for marks.** Options:
   - (a) **Native registers** — use `set-register` / `get-register` as the
     store. Pros: persistence via `savehist`/`desktop`, native UX. Cons:
     registers are global, so a "line mark in buffer X" needs a file+pos
     record and filtering by current buffer.
   - (b) **Our own store** — a buffer-local hash `pos → char`, mirrored to
     registers only when persistence is wanted. Pros: exact Neovim
     semantics (per-buffer lowercase marks). Cons: more code to own.
   - **Recommendation to decide:** (b) with registers as the persistence
     backend, to keep Neovim-like per-buffer lowercase semantics.

2. **Setting marks without Evil.** Need a native command (e.g. `m`-style in
   the new keymap) that prompts for a char and records the current line.
   Must decide the key (since `m` is a normal-state key in Evil and would
   be a plain insert or prefix natively).

3. **Jumping to marks / labels.** Currently labels jump via `sc-avy-goto-line`
   (read-key prefix matching). That part is pure Emacs already (`read-key`,
   `goto-char`) and should survive with only the `evil-*` calls removed.

4. **The visual-mode anchor hack.** `sc-avy-goto-line` and
   `sc-avy-goto-char-2` manually sync `mark-marker` to Evil's
   `evil-visual-mark` so Evil's post-command extends the selection. Natively,
   `set-mark` + `goto-char` already extends `region` with `transient-mark-mode`
   — the hack disappears entirely. **This simplifies the code.**

5. **Jumplist integration.** Every label jump currently calls
   `evil-set-jump` first. Natively, call `push-mark` (or `better-jumper`
   `better-jumper-set-jump`) before jumping, so `C-o` returns.

6. **Search counter (`sc--search-instance-str`).** Depends on
   `evil-ex-search-pattern` and `evil-ex-search-match-beg`. Replace with
   `isearch` state (`isearch-string`, `isearch-regexp`) plus the match count
   via `isearch-lazy-count` / `anzu`-style counting. Decide whether to keep
   the counter at all if `isearch` is the sole search backend.

### 2.4 Deliverables for Phase 1

- [ ] Written decision on source-of-truth (2.3.1) — record in `PLAN.md`
      appendix before code.
- [ ] Prototype: native `set-mark-char`/`jump-mark-char` commands + a
      proof that overlay rendering of marks works with registers as backend.
- [ ] Remove all `evil-get-marker`/`evil-set-marker`/`evil-del-marker`
      advice from `statuscolumn.el`, replaced by the new store.
- [ ] Verify visually: a line marked with `m a` shows `a` in the gutter,
      `' a` jumps there, marks survive a scroll, and mark glyphs match the
      previous Neovim-style layout.

Open question for you (answer before Phase 1 coding): **should lowercase
marks be per-buffer (Neovim behavior) or global (native register
behavior)?** My recommendation is per-buffer, persisted via registers.

---

## 3. Phase 2 — Jumplist

- Replace `jumpring.el` (Evil-internals rewrite) with either:
  - `better-jumper` (closest to Vim's jumplist, per-window, `C-o`/`C-i`), or
  - native `global-mark-ring` + `pop-global-mark`.
- Decide: `better-jumper` gives the most faithful `C-o`/`C-i`; native is
  less code. **Recommend `better-jumper`** since you already rely on
  `C-o`/`C-i` semantics via `jumpring`.
- Re-point every `evil-set-jump` call in `keybinds.el` and `statuscolumn.el`
  to the chosen jumplist API.

---

## 4. Phase 3 — Keybinding core

- Remove `evil`, `evil-collection`, `evil-leader`, `evil-surround` from
  `init.el` (sections 3, 3b, 3d) and delete `evil-config.el`.
- Replace `general-def` state-scoped calls with plain
  `:keymaps 'override` / mode-map bindings (general's non-evil path still
  works — `general` itself stays).
- Replace Evil window commands with native equivalents:
  `evil-window-*` → `windmove-*` / `other-window`, `evil-window-split` →
  `split-window-below`, `evil-window-delete` → `delete-window`.
- Replace Evil search/motion commands: `evil-search-next/previous` →
  `isearch-repeat-forward/backward`, `evil-goto-line` → `goto-line`,
  `evil-goto-first-line` → `beginning-of-buffer`.
- Decide the **leader** replacement (currently `evil-leader`): a native
  prefix key (e.g. `C-c` namespace or `SPC` via `general` without evil).
- Decide the **surround** replacement: `embrace` (closest to `evil-surround`
  feature set) or `surround.el`. Port `my/evil-surround-region-inline`'s
  "never break delimiters onto new lines" behavior as a custom command.

---

## 5. Phase 4 — Per-package conversion

Order chosen so each step is testable and the most coupled code is last.

1. **`theme.el`** (5 refs) — drop Evil ex-substitute / search faces; keep
   `isearch` / `lazy-highlight` faces.
2. **`evil-cursor.el`** (14 refs) — replace per-state cursor colors with a
   native cursor-type / color scheme driven by `overwrite-mode`,
   `buffer-read-only`, and the mode (e.g. terminal vs. edit). Decide the
   visual language (no normal/insert distinction remains).
3. **`doom-modeline.el`** (10 refs) — remove Evil state segment; keep the
   rest of the modeline.
4. **`keybinds.el`** (38 refs) — the big rewrite. Convert every `general-def`
   per state to native maps. Requires Phase 0 inventory to be complete.
5. **`jumpring.el`** (30 refs) — replace with Phase 2 design.
6. **`statuscolumn.el`** (50 refs) — replace the marks system per Phase 1,
   remove visual-anchor hacks, replace search counter per 2.3.6, drop the
   `evil-set-command-property` block.
7. **`neoscroll.el`** (32 refs) — rewire smooth-scroll to native scroll
   commands (`scroll-up-command`, `pixel-scroll-precision-mode`) and drop
   Evil motion integration.
8. **`ghostfire.el` / `broot.el`** (15 each) — remove `evil-ghostel` ESC
   routing and insert-state assumptions. Terminal ESC is then simply
   forwarded — the `broot-mode-hook` routing function
   (`my/broot--route-escape-to-terminal`) is deleted outright, which
   *simplifies* the code.
9. **`grease.el` — DELETE (not port).** Previously the heaviest single file (61 refs). Rewrite
   `evil-define-key` / `evil-ex-define-cmd` / visual-type logic as plain
   `define-key` on `grease-mode-map`, and reimplement the visual-type
   behavior (line vs. char selection) with `region` + `transient-mark-mode`.
10. **`dirvish/` — DELETE.** `dired.el`, `custom.el` — minor cleanups.

Each package step should be a separate commit so it can be bisected.

---

## 6. Phase 5 — Removal and cleanup

- Remove `evil`, `evil-collection`, `evil-surround`, `evil-ghostel`,
  `evil-cursor.el`, `evil-config.el` from `init.el` and the package list.
- Delete now-dead `patches/*.md` references to evil where they describe
  behavior no longer present (or mark them historical).
- Update `README.md` (21 Evil refs) to describe the native keymap.
- Grep gate: `rg -i evil --glob '!elpa/**' --glob '!patches/**'` must return
  nothing (except this PLAN.md and history docs).

---

## 7. Phase 6 — Verification

- Byte-compile every `.el` file (`emacs --batch`), with zero new warnings
  versus `main`.
- Start a fresh daemon and confirm no `void-function` / `void-variable`
  errors for any `evil-*` symbol.
- Walk the Phase 0 golden-reference workflow list end to end.
- Confirm `C-o` / `C-i`, label jumps, marks, visual-region extension, grease
  edits, terminal cd via M-t/M-e, and broot round-trips all work.

---

## Scope decisions (added)

- **NO MODAL BINDINGS, EVER.** Plain vanilla Emacs keymaps only. Every
  state-scoped binding (`general-def` with a state list, `evil-define-key`,
  `evil-*-state-map`, `evil-define-motion`) is removed, not ported. Bare-letter
  commands that only worked in normal state (`f F ; s S n N H L`) are dropped,
  not moved to a prefix. Evil is removed completely.


- **Remove `grease` and `dirvish` entirely.** Not to be ported. Their
  functionality is replaced by native Dired (and any native-compatible
  additions). `grease.el` (61 Evil refs) and `dirvish/` are deleted in
  Phase 4, and every binding/hook that references them (`grease-toggle`
  advice in `ghostfire.el`, `my/dired-*` in `keybinds.el`, `M-e`/`C-c f`
  routing) must be rerouted or removed.

- **Remove the pi-coding-agent integration entirely.** Delete `pi.el`,
  its `init.el` load line (`init.el:465`), the `pi-coding-agent` package
  entry in `custom.el:9`, the `keybinds.el` blocks (`p i *`, `t p`, and the
  `pi-coding-agent-input`/`-render` `general-def`s, lines ~348-411), and the
  README sections (`README.md:108-168`, `:226-228`, `:261`). Not a port.
  Note: `ghostfire.el` hits for the word "pi" are about foreground process
  names in comments, not the agent — leave them.

## Decisions (resolved)

| # | Topic | Decision |
|---|---|---|
| 1 | Marks scope | **Global, like registers** (not per-buffer). Use native `point-to-register` / `get-register` as the store. |
| 2 | Jumplist | **`better-jumper`**. |
| 3 | Surround | **`surround.el`**. |
| 4 | Leader key | **Undecided — to be designed per-binding in Phase 3.** |
| 5 | Mark-set key | **`C-SPC` stays native region marking** (`set-mark-command`). Named global register marks move to a separate key (TBD). The current global leader prefix on `C-SPC` (`init.el:241`) is **not** displaced by this decision, but it still conflicts with native `C-SPC` and must be relocated — see Open Items. |
| 6 | Search counter | **Dropped** unless native. `isearch` is the sole search backend; no custom evil-style counter. |

## Build log

- [x] **Step 1 (done):** removed `evil-cursor.el` and `evil-config.el` and
  their `init.el` sections 3b/3d. Verified: batch init load ok, daemon starts
  clean, features absent. `surround.el` NOT yet added (separate step).
- [x] Step 2: remove `jumpring.el`. Jumplist uses native `global-mark-ring`
  (option 1, user-approved). No `better-jumper`. `evil-set-jump` call sites
  are commented out, not replaced. `C-i` has no native forward-jump; it
  falls back to `indent-for-tab-command` (TAB) and is not rebound.
  DONE: jumpring.el deleted, its init load line removed, evil-set-jump call
  sites commented out (keybinds.el, statuscolumn.el). Batch load ok.
  Live-daemon restart NOT yet verified: restarting from the agent shell has
  been killed (exit 137) twice; restart must be run by the user.
- [x] Step 3: `keybinds.el` has NO modal/Evil code. All state-scoped bindings
  removed (f F ; s S n N H L gs, [C-i], operator motions, evil-ghostel ESC map).
  Leader `w` group -> native window commands. `my/diagnose-c-a` deleted.
  Pending check: `C-a` -> mark-whole-buffer overrides native move-beginning-of-line;
  needs user decision.
- [~] Step 4: strip Evil from `statuscolumn.el` — TABLED (see below).
  Mark reads go through `sc--mark-position` (returns nil, no store).
  Every visible line shows `?` in the mark column while the store is missing
  (`sc--line-mark-glyph`, gated by `sc--mark-store-missing-p`).
  Replace both with the register-backed store when it is designed.
- Search counter: the search source is read ONLY through `sc--search-regex`.
  While a search is active and that source is missing, the counter shows `?`
  (`sc--search-counter-missing`). The counter is to be redesigned later;
  keep changes confined to `sc--search-regex` and the counter function.
- [ ] Step 5: strip Evil from neoscroll, ghostfire, broot, doom-modeline, theme.
- [ ] Step 6: remove `evil` + `evil-collection` core and `custom.el` entries.
- [ ] Step 7: add `surround.el`, verify surround workflows.
- [ ] Step 8: full verification against golden-reference workflows.

## Open items created by the decisions

- **Leader relocation (required).** `C-SPC` is currently `:global-prefix`
  for the general leader (`init.el:241`) and documented in `README.md:51`.
  Native region marking needs `C-SPC`, so the leader must move. Decide in
  Phase 3 alongside item 4.
- **Register-mark key — RESOLVED:** use native keys. Set = `C-x r SPC`,
  jump = `C-x r j`.
- **Leader key — RESOLVED:** `C-c` is the leader prefix (replacing
  `C-SPC` at `init.el:241`). Caution: `C-c` is also the conventional
  major-mode prefix, so leader bindings must avoid colliding with mode
  maps (`C-c C-c`, `C-c C-k`, `C-c p`, etc.) — audit in Phase 0.
- **Surround key conflicts.** `surround.el` binds `s`-prefixed commands by
  default; confirm the prefix once the keymap inventory is done.
