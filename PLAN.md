# PLAN — emacs-raw

## Directive: testing (read before any change)

**Every change is tested. No exceptions.** A change without a test that fails before
it and passes after is not finished.

### Test layout

- **Root `tests/`** holds config-wide checks only: init loads, kept modules load,
  no Evil, keybinds live in `keybinds.el`, the doc is current, and similar.
  Run with `tests/run.sh`.
- **Each plugin has its own `tests/` folder, nested in the plugin's directory:**
  - `buffer-jumper/tests/` — run with `buffer-jumper/tests/run.sh`
  - `vai/tests/` — run with `vai/tests/run.sh`
  - `ghostel/tests/` — run with `ghostel/tests/run.sh`
  - Any new plugin gets `<plugin>/tests/` and its own `run.sh`, the same way.
- A plugin's tests live with the plugin. Root `tests/` must not hold a plugin's
  behaviour tests.

### What a test must do

1. **Be written first and watched fail.** Record the failure before implementing.
2. **Check the real thing.** Test the live key binding, the live function, or the
   loaded file. Do not test a stub, a copy, or a mock of the behaviour under test.
3. **Be order-independent.** Each test sets up and restores its own state. A test
   that passes only because an earlier test ran is a bug. (Example: a gate left
   switched off by one test silently broke later ones.)
4. **Fail loudly on missing dependencies.** Do not use `(require 'x nil t)` in a
   test to hide a missing package. Locate the package and error if it is absent.
5. **Load plugins by real path**, not by whatever happens to be on `load-path`.
6. **Be run before commit.** The full relevant suites must pass. Report the counts.

### Limits to state honestly

- Batch Emacs cannot open a live minibuffer or read terminal keypresses. Behaviour
  that depends on a real keypress or a rendered screen is **not verified by tests**.
  Say so, and ask the user to verify it in a live session.
- A passing headless test is not proof of a live keypress. Do not claim it is.

### Source-text guards

Where a change removes code (for example Evil), add a source-level test that fails
while the text is still present. This stops dead code from quietly coming back.

---

## Status

Branch `emacs-raw` is the minimal base: statuscolumn, tabline (now `buffer-jumper`),
ghostel (`ghostel/ghostfire.el`), neoscroll, vai, and the keybinds in `keybinds.el`.
Evil is removed from our code. The work below is grouped into major tasks, each with
minor tasks. Work the majors in order unless noted.

Reference designs (the target look and structure):
- statuscolumn: `../nvim/lua/config/statuscolumn.lua`
- statusline: `../nvim/lua/plugins/lualine.lua`

---

## Major 1 — smartwindow plugin (restore the old Alt-w behaviour)

Goal: a separate `smartwindow/` plugin that provides the two window commands the
old `M-w` / `M-W` behaviour used, and nothing else. Its own tests live in
`smartwindow/tests/`.

Behaviour (from the last version before removal, `b91e13f^`, `keybinds.el`):

- `smart-other-window`: with one window, split right and show the **alternate**
  (most recently viewed) buffer in the new window, then go there. With two or more
  windows, move to the other window.
- `smart-close-window`: close the current window. The last window in the frame is
  kept, and the message "Last window in frame, doing nothing" is shown.

- [x] **1.1 Tests first.** `smartwindow/tests/smartwindow-test.el` (5 tests). Watched
  the load fail first (no plugin).
- [x] **1.2 Plugin.** `smartwindow/smartwindow.el` provides `smart-other-window` and
  `smart-close-window`. Tests 5/5. Each deliberate break (ignoring the alternate
  buffer; closing the last window) was caught by the correct test.
- [x] **1.3 Binding (chosen: Option B).** `C-c C-o` is a prefix (`my/smartwindow-map`
  in `keybinds.el`): `C-c C-o o` = `smart-other-window`, `C-c C-o c` =
  `smart-close-window`. `C-c C-o` was verified free (not used anywhere, not a ghostel
  passthrough key). Test: `emacs-raw/smartwindow-keys`.
- [x] **1.4 Load in init.el.** `init.el` loads `smartwindow/smartwindow.el` before
  `keybinds.el`.
- [x] **1.5 Live verification (user).** Try `C-c C-o o` (split and alternate buffer
  when alone; cycle otherwise) and `C-c C-o c` (close; last window kept). Report how
  the prefix wait feels.

## Major 2 — Broot setup (file manager in a terminal)

Goal: a broot session you can open and close from anywhere, rooted at the current
directory, with `C-c C-o`-style family consistency and no Evil. The old design is
in `b91e13f^:broot/broot.el`; this rebuilds it on the kept base.

Facts established before this major (verified in the repo):

- `broot/broot.el` was **removed** in `b91e13f`, but `ghostel/ghostfire.el` still
  references it (`my/broot-sync-default-directory`, the `broot-mode` handler, and the
  `broot-mode` picker category). Those references are dangling until this major fixes
  them.
- The old toggle was `M-e` / `C-c C-e`. `C-c C-e` is a **ghostel passthrough** key
  (`keybinds.el:30`) and is bound to no command.
- The old ESC routing (`my/broot--route-escape-to-terminal`) depended on evil-ghostel.
  It must **not** be restored: evil is gone.
- **Chosen key: `C-c C-i`** (user decision). It is free as a command (checked live) but
  is currently a passthrough key. The user wants it to work **inside the terminal** too,
  so it is **removed from the passthrough list** and bound as a command that works in
  ghostel.

Behaviour to restore (from `b91e13f^`):

- Toggle: in a broot session, close it, ceding its directory to the terminal it came
  from (cd it, switch to it). Outside broot, open a session rooted at
  `default-directory`.
- The source terminal is remembered per session (`my/broot-source-buffer`), and
  broot's live directory is read from `/proc/<pid>/cwd`.
- If the source is not a live plain terminal, spawn a fresh terminal at broot's
  directory.

Tasks:

- [x] **2.1 Tests first.** `broot/tests/broot-test.el` and `broot/tests/run.sh` (10 tests),
  all passing now.
  Tests: the key `C-c C-i` resolves to the toggle in ordinary buffers AND inside a
  ghostel buffer; `C-c C-i` is no longer in `ghostel-keymap-exceptions`; the toggle
  opens a broot session when outside one and closes it when inside one; the
  cd-on-close behaviour; the live-directory read. Watch them fail first.
- [x] **2.2 Decide the passthrough change.** Remove `C-c C-i` from the passthrough list
  in `keybinds.el` so it reaches the command inside ghostel. Confirm this is the only
  passthrough change.
- [x] **2.3 Recreate `broot/broot.el`** (plugin, no key bindings): broot-mode, spawn,
  live-directory read, toggle, cd-on-close. No Evil. No ESC routing. Zoxide travel
  left out (depends on removed consult/zoxide code, optional).
- [x] **2.4 Verify the dangling references** in `ghostel/ghostfire.el` work with the
  restored plugin. Verified headlessly: `my/ghostel-cd-from-broot` spawns a terminal at
  broot's directory when none exists and kills the broot buffer (no error);
  `my/broot-sync-default-directory` reads a live directory. Two tests added to
  `broot/tests/`; a deliberate break of the handler was caught. The picker category
  (`broot-mode`) resolves because broot.el now defines the mode.
  OPEN QUESTION (not changed): the M-t handler (`my/ghostel-cd-from-broot`) cds the
  most recently used plain terminal, while the toggle's close (`my/broot--cd-source-on-close`)
  cds the terminal broot was opened from. Two targets for one plugin. Which should win?
- [x] **2.5 Bind `C-c C-i`** in `keybinds.el` to the toggle, with a test that asserts it
  in both contexts.
- [x] **2.6 Load in init.el** before `keybinds.el`, and regenerate
  `emacsification.md`.
- [x] **2.8 C-i shows as 5;5u in a ghostel terminal (fixed).** Typing C-i sent CSI-u
  (`5;5u`) instead of TAB. Cause: Emacs reports C-i as TAB (byte 9) OR as control+i. Ghostel's
  C0 workaround catches only the TAB form, so control+i went to the CSI-u encoder. Fix:
  `my/ghostel-send-tab` (ghostfire.el) bound to control+i in the semi-char map. Ghostel rebuilds
  that map from scratch, so the binding is re-applied by advice after each rebuild
  (keybinds.el). Advice depends on `ghostel--rebuild-semi-char-keymap`; the test
  `broot/ctrl-i-survives-ghostel-rebuild` fails loudly if that changes. C-c C-i is verified as
  a global binding: the chord and control+i both resolve in a live ghostel buffer.
  Tests: 16/16 broot; both ctrl-i tests fail when the advice is removed.
- [x] **2.7 Live verification (user).** Open broot with `C-c C-i` from a plain buffer
  and from inside a terminal; close it with `C-c C-i`; confirm the cd lands in the
  source terminal; confirm broot's keys (including ESC) reach broot.

## Major 3 — Text movement (avy)

Bind `avy-goto-char-timer` so point can jump to any visible text by typing a few
characters. The statuscolumn jump (Major 8) builds on the same avy plumbing.

- [x] **3.1 Decide the key.** `C-c C-j` (user sign-off). Verified free in the global map.
- [x] **3.2 Tests first.** `avy/tests/`: the key resolves to `avy-goto-char-timer` in a
  plain buffer and in a ghostel buffer (passthrough), and the binding lives only in
  `keybinds.el` (location test). Watch them fail.
- [x] **3.3 Load and bind.** Make `avy` a `use-package` entry in `init.el` with the
  defcustoms set in `:custom`; bind the key in `keybinds.el`. Watch 3.2 turn green.
  Done: `avy/tests/` (5 tests, `run.sh`). `C-c C-j` resolves to `avy-goto-char-timer` in a
  plain buffer and inside a terminal. Suites all green.
- [x] **3.4 Live verification (user).** Confirmed: `C-c C-j` jumps in plain buffers and in the terminal.

---

## Major 4 — Tabline UI and bottom bar

Goal: the top tabline reads as a group count plus named tabs, and a new bottom bar
(modeline) shows the scroll thumb, `line:column`, and the git branch with commit. Built on
stock `mode-line-format`, not doom-modeline (see the decision recorded below).

- [x] **4.1 Tabline group count (built).** Group glyph is the buffer count of the current group; the spec bar is the header line (old `line:` group block and overflow tail removed). Tests: `buffer-jumper/tests/tabline-render-test.el` (+ header-line test). Live probe confirms `█󰲬  aa  …     ss  …`. Original spec follows.
   The `󰲤`-style glyph shows the number of buffers in the
  current group, not the hidden-tab overflow. Today `my/ct--overflow-str` counts hidden
  tabs (`buffer-jumper/buffer-jumper.el` ~253–269, 497–507); change the glyph source to
  the group size. Tests first in `buffer-jumper/tests/`.
- [x] **4.2 Tabline layout (built).** `LABEL  PROCESS:USER  ICON` (filetype icon via nerd-icons, after the name, as tabs.lua does), 5-space separators, `█` marker. Whole-tab fit to window width (tabs.lua trim), never mid-label. Exact-string test `tabline/full-bar-matches-spec`. Original spec follows.
   Match the expected look: `█󰲤  aa  bash:firebat     ss  bash:firebat`.
  The leading `█` marks the active group; each tab shows its two-letter label (vai),
  the program name, and the path/title. Test the rendered string, not only the faces.
- [x] **4.3 Bottom bar layout (built).** `fireline/fireline.el`: thumb, `line:col`, branch:commit. Tests in `fireline/tests/` (8/8). Loaded in `init.el` and active: `fireline-enable` sets the global `mode-line-format`.
  Original spec follows. Left to right: scroll-thumb icon, `line:column`, then
  `branch : commit` (or a fallback icon when not in a git repo). Build with
  `mode-line-format`; the thumb reuses `sc--slice-icon` from `statuscolumn/statuscolumn.el` (the Emacs name; the nvim one is `SC.slice_icon`).
  Layout tests in `statusline/tests/` (new plugin folder).
- [x] **4.4 Git segment (built).** `fireline-git-info`, cached per directory, fallback `fireline-no-git-icon`; mutation-checked. Original spec follows.
   Branch and short commit from `git` run in the buffer's directory,
  cached per buffer and refreshed on save/focus, so redisplay never blocks. Fallback
  icon when outside a repo. Tests with a temp git repo and a non-repo directory.
- [x] **4.5 Theme (built).** nvim lualine palette applied: bar and tabline on `#2b2b2b`
  with `#ff4400` accent; every bar cell carries an explicit background; mode-line faces
  set to `#2b2b2b`. Picker: input line `#ff4400` on `#2b2b2b`; selected row `#2b2b2b` on
  `#1bfd9c`. Decision (user): inactive windows stay UNDIMMED, so the `#903f16` dim is
  not applied. Keep the bar a single line.
- [x] **4.6 Live verification (user).** Confirmed live (reloaded via `load` in the running
daemon): the fireline bar renders thumb (U+F0130), start/end caps (U+E0B4/U+E0B0),
`LINE:COL`, divider (U+E0BB), the git segment `main : 58a5b32`, and the `█` block
fill (U+2588); outside a repo the git slot shows the `∅` (U+2205) fallback. The new
position format is `" %3d: %3d"` (verified on a 4-digit line: `" 1234:   2"`).
NOTE: the "tabline group count" half of this item is OBSOLETE — the tab bar was
removed entirely in `b657fb7`; there is no tabline, `header-line-format` is nil, and
no group-count code remains. Only the bottom bar (fireline) survives from Major 4.

Decision record (doom-modeline): reviewed. Its HUD thumb is graphical-only (`display-graphic-p`),
and this Emacs runs in a terminal, so it would not render. Its position segment shows `L1`/`%p`,
not `line:col`, and its VCS segment does not show the short commit in the required form.
Building on `mode-line-format` matches the target exactly.

## Major 5 — Statuscolumn matches the nvim column

Goal: the Emacs gutter looks and behaves like `statuscolumn.lua`: static
top-to-bottom labels, a mark glyph, a search counter, a scrollbar slice icon, and a
mode glyph on the current line.

- [ ] **5.1 Audit against nvim.** Write down, per element, what Emacs does now versus
  nvim (labels, marks, search counter, slice icon, mode glyph, gitsign, wrap icon,
  bolt icon, current-line bump). Record gaps in this file.
- [ ] **5.2 Static labels.** Confirm labels are assigned top-to-bottom and stay put
  as the cursor moves (matches `build_label_map`). Test first.
- [ ] **5.3 Mark store (replaces the `?` stub).** Design and implement the
  register-backed mark store that `sc--mark-position` reads. Decision already made:
  marks are global, like registers. Test first.
- [ ] **5.4 Mark glyph layout.** Mark glyph at the fixed column left of the label,
  recency as tiebreaker, `:delmarks` equivalent clears it immediately. Test first.
- [ ] **5.5 Search counter.** Re-derive the count from isearch (the sole search
  backend). Shown only while a search is active. Test first.
- [x] **5.6 Gitsign (diff-hl re-integration).** Render git-change indicators in
  the left margin, next to the jump labels. The working pre-emacs-raw approach
  is `diff-hl-margin-mode` (NOT hand-rolled statuscolumn glyphs): diff-hl draws
  the change glyph into the 2-cell left margin via `display (margin left-margin)`,
  while statuscolumn draws its jump labels via `line-prefix` — two adjacent
  columns, no collision. Restored as `diff-hl.el` (loaded after statuscolumn):
  `diff-hl-margin-symbols-alist` (Nerd Font `+`/`✕`/`↯` glyphs), `global-diff-hl-mode`,
  `diff-hl-margin-mode`, `diff-hl-flydiff-mode`, themed `diff-hl-margin-*` faces
  (#ff4400 on #2b2b2b), and `left-margin-width 2`.
  Tests: `emacs-raw/diff-hl-margin-integration` in root `tests/` (margin/global
  modes on, symbols alist, width, themed faces). 27/27 root.
- [ ] **5.7 Slice icon and mode glyph.** Scrollbar-thumb slice icon on the current
  line, and a mode glyph for the current state. Test first.
- [ ] **5.8 Colours.** Apply the nvim palette (accent `#ff4400`, background
  `#2b2b2b`, muted `#8c8c8c`, `#903f16`). Verify live only (rendering is not testable
  headlessly).
- [ ] **5.9 Live verification (user).** Confirm the gutter in a real session.

## Major 6 — Statusline (modeline) in the lualine style

Goal: a simple statusline with the same structure as `lualine.lua`: sections `a`, `b`,
`c` (and `x`), a small colour theme table, and a few components. Deliberately simple.

- [ ] **6.1 Decide: reuse doom-modeline or build our own.** Options:
  - (a) Reuse `doom-modeline`, configured to match the lualine section layout.
  - (b) Build a small `modeline.el` plugin with the lualine structure.
  Recommendation to decide before coding: a small own plugin, because doom-modeline's
  structure does not match the lualine section model and the goal is simplicity.
  Ask the user before choosing.
- [ ] **6.2 Section layout.** `a` = mode/scrollbar, `b` = location and git branch,
  `c` = search count and diff, `x` = extra. Match `lualine.lua`'s `sections`. Test
  first (the components render the expected strings).
- [ ] **6.3 Theme table.** Port `my_custom_theme` (normal, insert, visual, replace,
  inactive) to Emacs faces. Test first.
- [ ] **6.4 Caps and separators.** Port the segment-B start and end caps. Test first.
- [ ] **6.5 Remove doom-modeline** if option (b) is chosen; ensure no stray
  `doom-modeline` load remains.
- [ ] **6.6 Live verification (user).**

## Major 7 — Keep the plan honest

- [ ] **7.1** Remove the vendored `evil`, `evil-collection`, and `pi-coding-agent`
  packages from the tracked `elpa/` directory (still in git, unused).
- [ ] **7.2** Write up the `C-c` leader and binding policy.
- [ ] **7.3** Live verification list (user): picker keys, tab labels, smooth scrolling
  (`C-v` / `M-v`), avy jumps in the statuscolumn, terminal process names updating.

---

## Major 8 — Statuscolumn jump keybind

A key that puts the statuscolumn in "jump mode"; the next character typed inside
the statuscolumn moves point to the line it labels.

- [ ] **8.1 Design the jump.** Reuse the statuscolumn's line labels (static, top to
  bottom) as the target characters. Pressing the key arms the mode; a character that
  matches a visible label moves point to that line; any other key cancels. State the
  approach and wait for sign-off.
- [x] **8.2 Pick the key.** `C-c M-j` (user sign-off). Bound to the existing `sc-avy-goto-line`; the decoder maps ghostty's M-j CSI-u. Verified in the live config.
- [ ] **8.3 Tests first.** `statuscolumn/tests/`: a label maps to its line; an
  unmatched key cancels without moving point; the key arms the mode; the binding is only
  in `keybinds.el`. Watch them fail.
- [ ] **8.4 Implement.** Add the jump command to `statuscolumn/statuscolumn.el` (functions only) and
  bind it in `keybinds.el`. Watch 7.3 turn green.
- [ ] **8.5 Live verification (user).** Press the key, then a label, and confirm point
  moves to that line.

---

## Next

Majors 1 (smartwindow), 2 (broot), 3 (avy), and 4 (bottom bar) are complete.
Major 4's tabline sub-goals are obsolete (the tab bar was removed in `b657fb7`);
only the fireline bottom bar remains, and it is live-verified (4.6).

The active major is **Major 5 — Statuscolumn matches the nvim column**. Its gitsign
(5.6, diff-hl) is done; the open work is 5.1 (audit against nvim), 5.2 (static
labels), 5.3 (mark store), 5.4 (mark glyph), 5.5 (search counter), 5.7 (slice/mode
glyph), 5.8 (colours), and 5.9 (live verification). Start with 5.1 (audit) to record
the gaps, then 5.3 (mark store, replacing the `?` stub).

After Major 5 come Major 6 (statusline), Major 7 (housekeeping), and Major 8
(statuscolumn jump, `C-c M-j`; 8.2 is done, 8.1 and 8.3–8.5 remain).
