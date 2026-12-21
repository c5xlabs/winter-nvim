# Dashboard windows — layout decision and behaviour

## Decision: three floating panes, or the same panes in a tab

The dashboard is a search box, the status grid, and the services, opened with
`nvim_open_win`. By default they float over the editor, because the usual visit is
short: open, find a worktree, go there. `dashboard.position = "tab"` puts the same
panes in a tab of ordinary windows, for keeping the dashboard around.

There is no window library: three panes that move, resize and close together are
placed by one pure function, `winter.dashboard.layout.place`. The grid is two-dimensional, and
drawing one in a picker's list means overriding snacks internals, so the dashboard is
not a picker. It copies the picker's behavior instead: where a key has a meaning in
the pickers, it has the same one here unless the grid gives a reason not to.

## Look

- The float takes its background, border, title and prompt from the `SnacksPicker*` groups, so a theme that styles
  the pickers styles it too. Without snacks it has Neovim's own float colors.
- In the grid only the selected cell is bright, repo names included, because the keys
  act on the cell; the rest of its row has a fainter tint.
- The services pane has a selection of its own, a whole scope or one service, which
  follows the grid's environment until the pane is entered. `u` `d` `r` act on it.
- It opens on the grid, unlike a picker: the dashboard is for getting around, and finding
  is one key away (`/` clears and types, `i` resumes).
- The selection stands in for the cursor, which is hidden while the grid has focus.
- The pane with the keyboard has a lit border and the theme's background; the others are
  darker, since typing means something else in each.
- Every pane sets `winhighlight`, even to nothing. A new window otherwise inherits the
  value another plugin left behind, such as a file tree's.
- Columns widen toward the widths of winter's own dashboard where there is room, and
  the legend sits centered on the last line.

## Focus in the float

- Moving the selection has keys that also work while typing a search: `<C-h/j/k/l>`.
- Ending insert mode stays in the search box, as in a picker, so the search can be
  edited in normal mode.
- Global mappings are covered in all three panes (`winter.ui.keys`), because they act on the
  windows behind. Winter's own keep working, as do keys that only stand for another.
- `<C-w>` motions are remapped to lead only from pane to pane. Neovim's own would
  reach the windows behind.
- Focus is never forced back: that flickers, and breaks the keys that caused it.
  Entering a window behind closes the dashboard instead, as it does a picker.
- Another tab is not a window behind, so a diff leaves the dashboard open.

## Consequences

- The panes live and die together. A file opened in one moves to the window behind
  the float; in a tab it stays and the other panes close.
- Window options are set per window and buffer (`vim.wo[win][0]`), so they do not
  stick to a file opened there.
- The grid buffer persists between uses; the search and service buffers do not.
