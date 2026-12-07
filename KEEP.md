# emacs-raw — kept set

Branch `emacs-raw` strips the config down to a minimal base. Only these are kept:

| file | role |
|---|---|
| `statuscolumn/statuscolumn.el` | statuscolumn with letter jump labels |
| `tabline.el` | tab bar (renamed from `MRU-tabs.el`) |
| `ghostel/ghostfire.el` | ghostel terminal (not evil-ghostel) |
| `neoscroll.el` | smooth scrolling |
| `init.el` | minimal loader for the kept set only |

Everything else is removed, and its config (in `init.el`, `keybinds.el`,
`custom.el`) is removed with it.

Dependencies of the kept set: `cl-lib`, `rx` (built in), `use-package`,
`ghostel` (package), and `ghostel`'s runtime deps as required by it.

## Status

- [x] Removed every non-kept Elisp module and its load/config.
- [x] `MRU-tabs.el` renamed to `tabline.el`, identifiers renamed to `tabline-*`
      / `my/tabline-*`. Only the prose word "MRU" remains.
- [x] `init.el` rewritten: package bootstrap + plain defaults + the four kept
      modules. Batch load passes (exit 0).
- [ ] **Strip Evil from `statuscolumn/statuscolumn.el`** (evil-set-jump, evil-visual-state-p,
      evil-ex-pattern-ignore-case, evil-set-command-property). Not done.
- [ ] **Strip Evil and the consult/vertico/embark travel code from
      `ghostel/ghostfire.el`.** Not done.
- [ ] Remove the `sc--init` dependency from neoscroll only if statuscolumn is
      ever dropped (currently fine: statuscolumn loads first).
