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
Evil is removed from our code. Remaining work is listed below.

### Done

- Evil stripped from `neoscroll.el`, `ghostel/ghostfire.el`, `statuscolumn.el`.
- `buffer-jumper`: consult-based picker (`C-c C-l`), tab bar with vai labels,
  global kill (`C-c C-k`), picker delete (`C-c C-d`).
- `vai`: two-letter home-row label generator.
- `emacsification.md` regenerated; generator covers `use-package` modules; pre-commit
  hook regenerates it.

### Open

- Verify in a live session (cannot be tested headlessly): picker keys, tab labels,
  smooth scrolling (`C-v` / `M-v`), avy jumps in statuscolumn, terminal process
  names updating.
- Remaining vendored packages still tracked under `elpa/`: `evil`,
  `evil-collection`, `pi-coding-agent`. Nothing loads them, but they remain in git.
- Mark and search stores in statuscolumn are stubs showing `?`. The real
  register-backed mark store is not designed yet.
- Leader and binding policy for `C-c`: not yet written up.

---

## Next

Ask the user for the next order of business.
