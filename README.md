# winter.nvim

[![CI](https://github.com/paul-gross/winter-nvim/actions/workflows/ci.yml/badge.svg)](https://github.com/paul-gross/winter-nvim/actions/workflows/ci.yml)
[![License: FSL-1.1-ALv2](https://img.shields.io/badge/License-FSL--1.1--ALv2-blue.svg)](LICENSE)

Neovim integration for [winter](https://github.com/paul-gross/winter) workspaces.

📚 **Documentation:** <https://paul-gross.github.io/winter-docs/>

This plugin provides rich editor integration with winter workspaces. Integrated features:

- **Workspaces picker** — find every winter workspace on your machine, with a mini dashboard of the highlighted one as preview.
- **Worktrees picker** — a [snacks.nvim](https://github.com/folke/snacks.nvim) fuzzy-finder over every `<env>/<repo>` feature-environment worktree and standalone repository; jump Neovim's working directory into it, restoring a saved session if one exists.
- **Workspace status dashboard** — a floating window, or a tab, with the state of every standalone and feature worktree, a search box that jumps to any of them, and the services beside it.
- **Cross-repo diff viewer** — aggregated multi-repo feature diff via [paul-gross/codediff.nvim](https://github.com/paul-gross/codediff.nvim), with branch/uncommitted/staged variants.

<!-- Screenshot placeholder: add a GIF or PNG of the picker in action -->
<!-- ![winter.nvim picker](https://github.com/paul-gross/winter-nvim/assets/screenshot.gif) -->

---

## Requirements

| Dependency | Minimum version |
|---|---|
| Neovim | 0.10+ (`vim.system` requires 0.10) |
| [folke/snacks.nvim](https://github.com/folke/snacks.nvim) | latest stable |
| [winter CLI](https://github.com/paul-gross/winter) | the Rust CLI, on `$PATH` (a Python source tree through `--winter=PATH`, see below) |
| [paul-gross/codediff.nvim](https://github.com/paul-gross/codediff.nvim) | latest (optional — required for `:WinterDiff` and dashboard quick-diffs) |

Run `:checkhealth winter` after installation to confirm everything is wired up.

---

## Installation

### lazy.nvim (recommended)

```lua
{
  "paul-gross/winter-nvim",
  dependencies = {
    "folke/snacks.nvim",                    -- required (pickers)
    "paul-gross/codediff.nvim",             -- optional (required for :WinterDiff and dashboard quick-diffs)
  },
  opts = {},
  -- optional keymaps (entry-point keymaps are the USER's responsibility — not auto-registered):
  -- keys = {
  --   { "<leader>fw", "<cmd>WinterWorktrees<cr>",  desc = "Winter: find workspace" },
  --   { "<leader>fd", "<cmd>WinterDashboard<cr>",  desc = "Winter: workspace dashboard" },
  -- },
}
```

### Manual keymap example

```lua
vim.keymap.set("n", "<leader>fw", "<cmd>WinterWorktrees<cr>",  { desc = "Winter: find workspace" })
vim.keymap.set("n", "<leader>fd", "<cmd>WinterDashboard<cr>",  { desc = "Winter: workspace dashboard" })
```

### packer.nvim

```lua
use {
  "paul-gross/winter-nvim",
  requires = {
    "folke/snacks.nvim",          -- required
    "paul-gross/codediff.nvim",   -- optional (diff features)
  },
  config = function()
    require("winter").setup()
  end,
}
```

---

## Configuration

All configuration is optional — unspecified fields inherit their defaults.

```lua
require("winter").setup({
  -- The winter CLI executable name, or a full path if not on PATH.
  winter_cmd = "winter",  -- string

  -- Global args inserted immediately after winter_cmd and before the subcommand
  -- on every winter invocation. NOTE: --winter=PATH must be the FIRST argument
  -- after the executable; the plugin guarantees this ordering automatically.
  -- Example: run a specific winter-cli source tree during development:
  winter_args = {},  -- string[]
  -- winter_args = { "--winter=/home/me/ws/alpha/winter" },

  -- Load existing Neovim sessions when switching directories.
  -- When true, switch_to() loads a session file if one already exists for the
  -- target path. Does not create new sessions unless create_sessions is also true.
  use_sessions = true,  -- boolean

  -- Save a Neovim session on switch so future visits restore your layout.
  -- When false (default), winter only LOADS sessions that already exist and
  -- otherwise just :cd's — it never creates session files on its own.
  -- Set to true to have winter write a session after each switch.
  create_sessions = false,  -- boolean

  -- Directory where per-path session files are stored.
  -- Created automatically on first use.
  session_dir = vim.fn.stdpath("state") .. "/winter-nvim/sessions",  -- string

  -- Vim cd command used when switching directories.
  -- "cd" (global), "tcd" (tab-local), or "lcd" (window-local).
  cd_command = "cd",  -- string

  -- Options for the snacks.nvim picker window.
  picker = {
    -- snacks.nvim layout name (e.g. "default", "ivy", "telescope").
    -- nil uses the snacks default layout.
    layout = nil,  -- string | nil
  },

  -- Optional keymaps registered during setup().
  keymaps = {
    -- If set, maps this key in normal mode to open the worktrees picker.
    open = nil,  -- string | nil  e.g. "<leader>fw"
  },

  -- Configuration for the cross-repo diff viewer (:WinterDiff).
  diff = {
    -- Default mode: "branch" (commits ahead of origin), "uncommitted" (working tree), or "staged".
    mode = "branch",  -- string

    -- Optional codediff layout override: "inline" | "side-by-side". nil uses codediff's default.
    layout = nil,  -- string | nil
  },

  -- Where :WinterWorkspaces looks for workspaces: below each directory, at most
  -- `depth` levels down. See "Finding workspaces".
  workspaces = { dirs = { "~" }, depth = 4 },

  -- Configuration for the workspace status dashboard (:WinterDashboard).
  dashboard = {
    position = "float",  -- or "tab"
    size = { width = 0.9, height = 0.9 },  -- of the float: fractions, or cells when above 1
    title = "Winter Dashboard",
    -- Change keys: an action name, a function(sel, ctx), or false to unmap.
    keys = {},
    -- The same in the services pane, where sel is the selected scope or service.
    service_keys = {},
    -- How often the status and the services are read, in milliseconds.
    refresh = { status = 30000, services = 5000 },
    -- Comfortable widths of the grid's columns, as far as the window allows.
    columns = { repo = 42, other = 22 },
    -- Width of the services pane, and the editor width from which it goes beside the grid.
    services = { width = 50, beside_from = 120 },
    -- How much darker the panes without the keyboard are, on dark and light backgrounds.
    inactive_shade = { dark = 0.66, light = 0.92 },
  },
})
```

---

## Commands

| Command | Description |
|---|---|
| `:WinterWorktrees [winter-args...]` | Open the worktrees picker |
| `:Winter [worktrees\|workspaces\|diff\|dashboard\|tui\|refresh] [winter-args...]` | Umbrella dispatcher; no args defaults to worktrees. `tui` toggles winter's own terminal dashboard in a float |
| `:WinterWorkspaces` | Find a winter workspace and switch to it |
| `:WinterDiff[!] [env] [--repo <name>] [winter-args...]` | Open the cross-repo diff viewer for `env` (default: `alpha`); `!` forces uncommitted mode |
| `:WinterDashboard [winter-args...]` | Toggle the workspace status dashboard |
| `:WinterRefresh` | Refresh the dashboard (no-op if not open) |

### `:WinterDiff` — cross-repo feature diff viewer

Opens the aggregated cross-repo diff for a winter feature environment using [paul-gross/codediff.nvim](https://github.com/paul-gross/codediff.nvim) as the renderer. codediff computes diffs from repo worktree roots and git revisions, opening its own diff explorer in a new tab with native navigation, file-list, syntax highlighting, and stage/unstage support.

```vim
:WinterDiff              " branch diff for env alpha (config.diff.mode)
:WinterDiff beta         " branch diff for env beta
:WinterDiff!             " uncommitted working-tree diff for alpha (bang forces uncommitted)
:WinterDiff! beta        " uncommitted diff for beta
:WinterDiff beta --repo winter          " single-repo scope
:WinterDiff gamma --winter=/home/me/ws/alpha/winter   " with per-invocation winter-args
```

The `[env]` argument is the first positional argument (default: `"alpha"`). `--repo <name>` limits the diff to a single repo worktree. Any remaining arguments are passed as global winter args for that invocation, overriding `config.winter_args` — useful for running a Python source tree with `--winter=PATH`.

**Modes:**
- **`branch`** — committed diff: HEAD vs `origin/<main_branch>` (uses `codediff.diff_repos`)
- **`uncommitted`** — working-tree changes: staged + unstaged + conflicts (uses `codediff.diff_repos_uncommitted`)
- **`staged`** — routes to the uncommitted explorer; codediff's working-tree view surfaces a "Staged Changes" group within the same explorer

codediff's explorer provides its own navigation keymaps (next/prev hunk, next/prev file, file-list, etc.). winter.nvim does NOT impose buffer-local commands.

#### Lua API

```lua
-- Open diff for env "alpha" (uses config.diff.mode)
require("winter").diff()

-- Open for a specific env and mode
require("winter").diff({ env = "beta", mode = "uncommitted" })

-- Single-repo scope
require("winter").diff({ env = "beta", repo = "winter" })

-- With a per-invocation winter_args override
-- Against another base than origin/<main_branch>
require("winter").diff({ env = "beta", base = "HEAD~1" })

-- With a per-invocation winter_args override: a Python winter source tree
require("winter").diff({ env = "gamma", winter_args = { "--winter=/path/to/winter-source" } })
```

An autocmd `User WinterDiffOpened` fires after dispatch with `data = { env, repo, mode }` — use it to react to diff opens without the plugin imposing keymaps.

### Optional winter-args pass-through

All commands accept optional extra arguments that override `config.winter_args` for that single invocation.

`--winter=PATH` runs a Python winter source tree, whose commands are spelled differently (`ws status --json` for `workspace status --json`, and so on); the plugin switches every command to that spelling when it sees the argument. Without it, the executable must be the Rust winter CLI.

The command lines in "How it works" below are the Rust spellings.

```vim
" Run a Python winter source tree (--winter=PATH must be first — the plugin handles ordering):
:WinterWorktrees --winter=/home/me/ws/alpha/winter
:Winter worktrees --winter=/home/me/ws/alpha/winter
:WinterDiff beta --winter=/home/me/ws/alpha/winter
```

Tab completion on `:Winter <Tab>` lists available subcommands.

### Picker keymaps

| Key | Mode | Action |
|---|---|---|
| `<c-s>` | insert / normal | Hide or show the git status column |

### Lua API

```lua
-- Open the worktrees picker programmatically
require("winter").worktrees()

-- Open with a per-invocation winter_args override
require("winter").worktrees({ winter_args = { "--winter=/path/to/winter-source" } })

-- Switch directly to a path (useful for scripts)
require("winter").switch_to("/abs/path/to/worktree", "alpha/winter")

-- Find a winter workspace on this machine and switch to it
require("winter").workspaces()

-- Toggle winter's own terminal dashboard in a float
require("winter").tui()
```

---

### `:WinterDashboard` — workspace status dashboard

Opens a floating window in the manner of a picker. On the left, a search line over
the dashboard: standalone repositories with their latest commits, then feature
repositories as a grid with a row per repo and a column per environment. On the
right, service states (below on a narrow screen).

`<A-w>` cycles through the panes, and `<C-w>` with `h` `j` `k` `l` moves between them. Going to a window behind, or
closing any pane, closes the dashboard; a diff opens in its own tab and leaves the
dashboard where it was. With `position = "tab"` the panes are ordinary windows in a
tab of their own instead, to keep around next to your code.

```vim
:WinterDashboard     " open / toggle the dashboard
:WinterRefresh       " refresh (triggers workspace status --json, re-renders)
```

#### Search

The dashboard opens on the grid: it is for getting around, not a picker. `/` starts a new
search and `i` carries on with the last one. Type parts of an environment and repo, as in
the pickers: `betacontext` finds `beta/winter-context`. The best match is selected first; `<Tab>`
and the other next-match keys then go through the rest top to bottom, left to right. `<C-n>` and `<C-S-n>` (or
`<C-p>`, where the terminal cannot send `<C-S-n>`) step through the matches,
`<C-h>` `<C-j>` `<C-k>` `<C-l>` move the selection from there without leaving the box
(in the grid too, when it floats),
`<CR>` moves to the grid with it selected, where single letters are keys, and a second
`<CR>` goes there; `/` returns to the box. In the box `<CR>` only ever goes to the grid,
match or not, and never acts. `<Esc>` stays in the box in normal mode, to edit the
search with `dd`, `cw` and so on.

#### Dashboard keymaps

Your global normal-mode mappings are switched off in the dashboard, except those that
run winter's commands. To have one there, add it to `dashboard.keys`.

Keys that type nothing, such as `<C-…>` and `<CR>`, work in the search box too.


| Key | Action |
|---|---|
| `<C-h>` `<C-j>` `<C-k>` `<C-l>` | Move between cells while typing; in the grid only when it floats, as in a tab they are left to your window mappings |
| `h` `j` `k` `l`, arrows | Move between cells; other motions work too |
| `/` | Start a new search; in the search box's normal mode, go back to the grid |
| `i` | Carry on with the search |
| `<C-e>` / `<C-y>` | One row down, up, also while typing |
| `<C-d>` / `<C-u>`, `gg` / `G` | Half a page down, up; first, last row |
| `<C-Up>` / `<C-Down>` | Older, newer search |
| `<Tab>`, `<S-Tab>` (also with `<C-…>`) | Next, previous match; without a search, next, previous row |
| `<Down>` / `<Up>` in the search box | Next, previous match |
| `<C-n>` / `n`, `<C-S-n>` / `<C-p>` / `N` | Next, previous match |
| `<CR>` / `o` / double click | Change directory to the selection (restoring its session) |
| `d` / `D` | Diff the repo / the whole environment, in `config.diff.mode` |
| `a` / `A` | The same against `origin/<main_branch>` (a standalone: against its upstream) |
| `s` / `S` | The same against `origin/master` |
| `e` / `E` | The same against `HEAD~1` |
| `f` / `gr` | Find files / grep in the selection |
| `gl` | Git log of the repo |
| `y` | Yank the path |
| `<C-f>` / `<C-b>` | Scroll the services |
| `<A-p>` / `<A-m>` | Hide the services / maximize |
| `?`, `<C-/>`, `<C-S-/>` | List the keys; with Ctrl also while typing |
| `r` | Refresh |
| `T` | Open winter's own terminal dashboard, also `:Winter tui` |
| `q` / `<Esc>` | Close; while typing, `<Esc>` only ends insert mode and `<C-c>` closes |

In the services pane, `j` `k` (and the other up and down keys) select a whole
environment or one of its services, and act on it:

| Key | Action |
|---|---|
| `u` | Start (`winter workspace service up`) |
| `d` | Stop (`… service down`) |
| `r` / `R` | Restart (`… service restart`) |

Until you go into the pane, its selection follows the environment selected in the grid.
A notification says when the command starts and how it ended.

Environment names, repo names and standalones can be selected like the grid
itself; on an environment name, `d` diffs the whole environment. A repo name
stands for its source checkout, whose state follows the name unless it is clean.

Change keys with an action name, your own function, or `false`:

```lua
dashboard = {
  keys = {
    ["<c-g>"] = "grep",
    gs = function(sel, ctx)
      ctx.close()
      vim.cmd("!git -C " .. vim.fn.shellescape(sel.path) .. " status")
    end,
    T = false,
  },
},
```

`sel` has `kind`, `env`, `repo`, `label` and `path`. `dashboard.service_keys` does
the same in the services pane, where `sel` is `{ env, service? }`. See
`lua/winter/dashboard/actions.lua` for the action names and `ctx`.

#### `:WinterDashboardDiff [scope] [mode]`

Buffer-local command available inside the dashboard buffer:

```vim
:WinterDashboardDiff              " repo diff, branch mode (explicit; d uses config.diff.mode)
:WinterDashboardDiff env          " env-wide diff, branch mode (explicit; D uses config.diff.mode)
:WinterDashboardDiff repo uncommitted  " repo uncommitted diff
:WinterDashboardDiff env staged        " env staged diff (routes to uncommitted explorer)
```

Tab-completes scope (`repo`/`env`) and mode (`branch`/`uncommitted`/`staged`).

#### Dashboard Lua API

```lua
-- Toggle the dashboard
require("winter").dashboard()

-- Refresh programmatically
require("winter").dashboard_refresh()

-- Get current selection (returns { kind, env, repo, label, path } or nil)
require("winter").dashboard_selection()

-- Open diff for the current selection
require("winter").dashboard_diff({ scope = "repo", mode = "branch" })
require("winter").dashboard_diff({ scope = "env",  mode = "uncommitted" })
```

The quick-diff keys (`d`/`D`, `a`/`A`, `s`/`S`, `e`/`E`) hand the status already on screen to the diff, so there is no extra CLI round-trip.

#### Dashboard state colors

Each worktree cell is colored according to its git status:

| Color | Meaning | Highlight group |
|---|---|---|
| green | commits ahead of main (`+N`) | `WinterDashAhead` |
| yellow | commits behind main (`-N`) | `WinterDashBehind` |
| red | uncommitted working-tree changes (`N files`) | `WinterDashDirty` |
| cyan | tracking branch diverged from remote feature branch (`[+A,-B]`) | `WinterDashDiverged` |
| orange | unborn upstream — local commits exist but no remote tracking ref (`[+]`) | `WinterDashUnborn` |
| dim | clean (zero ahead/behind/dirty) — rendered as `·` | `WinterDashClean` |

Environment name badges (extension indicators) are rendered in `WinterDashBadge` (`Special`). All groups link to standard Neovim highlight groups via `default = true`, so colorschemes override them naturally.

#### Quick-diffs (codediff.nvim)

`d` opens a diff for the currently selected repo cell (using `config.diff.mode`); `D` opens an env-wide diff for all repos. The base-specific keys open committed diffs against a fixed revision regardless of mode. All of these open in a new codediff tab (`:WinterDiff` behaviour). For uncommitted or staged variants use `:WinterDashboardDiff`:

| Keymap / command | Scope | Base / mode |
|---|---|---|
| `d` | repo | `config.diff.mode` (default: `origin/<main_branch>`) |
| `D` | env | `config.diff.mode` (default: all repos) |
| `a` | repo | `origin/<main_branch>` (fixed) |
| `A` | env | `origin/<main_branch>` (fixed, all repos) |
| `s` | repo | `origin/master` (fixed) |
| `S` | env | `origin/master` (fixed, all repos) |
| `e` | repo | `HEAD~1` (fixed) |
| `E` | env | `HEAD~1` (fixed, all repos) |
| `:WinterDashboardDiff repo uncommitted` | repo | uncommitted |
| `:WinterDashboardDiff env staged` | env | staged (routes to uncommitted explorer) |

Outside an environment there is no worktree to compare: a repo name diffs its source checkout, against the main branch
its worktrees report, and a standalone or the workspace repo diffs against the branch it tracks, as the status document
gives no main branch for them.

#### `User WinterDashboard*` events

| Event | When | `data` payload |
|---|---|---|
| `WinterDashboardOpened` | dashboard opened | `{ buf }` |
| `WinterDashboardRefreshed` | async refresh finished re-rendering | `{ buf }` |
| `WinterDashboardSelectionChanged` | cursor moved to a new cell | `{ buf, selection }` |

```lua
vim.api.nvim_create_autocmd("User", {
  pattern = "WinterDashboard*",
  callback = function(ev)
    local data = ev.data
    -- data.buf is always set; data.selection only for SelectionChanged.
  end,
})
```

#### Dashboard `setup` options

All dashboard options, with their defaults, are under `dashboard` in [Configuration](#configuration).

#### Scope note

The dashboard reads; it does not fetch, pull, push or merge. Press `T` for
winter's own dashboard, which does.

---

## How it works

### Workspace root discovery

When the picker is opened, the plugin walks up the directory tree starting from
the current buffer's file directory (falling back to `cwd` if the buffer has no
associated file). The workspace root is the first ancestor directory that
contains `.winter/config.toml`, as the winter CLI finds it. A bare `.winter/`
does not count: services leave one, with only logs and state, in each
environment.

If no such ancestor is found, the plugin emits a clean message and returns
without opening a picker:

```
winter.nvim: not inside a winter workspace
```

### Data source

Once the root is found, the plugin runs:

```
winter [global-args] workspace inspect worktrees --json
```

with `cwd` set to the workspace root. The `global-args` come from
`config.winter_args` (or the per-invocation override). The command returns a
JSON array; each element has these keys: `kind` (`"worktree"` or
`"standalone"`), `env`, `repo`, `name`, `label`, and `path`. The `label`
(e.g. `"alpha/winter"` or `"winter-context"`) is what the fuzzy matcher
operates on.

The CLI call is **asynchronous**: the picker is driven by a native snacks
finder that runs `winter` via `vim.system(…, on_exit)` off the UI thread. The
picker window opens immediately with a loading indicator and populates when the
CLI returns — Neovim is never frozen while the call is in flight. snacks also
cancels the in-flight call if the picker is closed before it returns.

### Dashboard data source

The dashboard calls:

```
winter [global-args] workspace status --json
```

asynchronously via `vim.system(…, on_exit)`, then parses the JSON and renders the env×repo grid. A `vim.uv` repeating timer refreshes it in the background every `dashboard.refresh.status` milliseconds (default 30 seconds, the poll rate of winter's own dashboard) so the display stays current, and coming back to the dashboard from another tab or window reads it again. The initial fetch runs immediately on open; the timer fires for subsequent updates.

Service states come from `winter workspace service status --json` every `dashboard.refresh.services` milliseconds (default 5 seconds).
Standalone paths come from `inspect worktrees`; their latest commits, and the state
of the workspace repo itself, from git.

A non-zero exit code from `winter workspace status` is treated as success if it reflects a dirty/ahead/behind workspace state (the CLI exits non-zero semantically in those cases); only genuine errors surface as notifications.

### Git status and preview (picker)

The list shows at once. Behind it, the picker runs `winter [global-args]
workspace status --json` and fills in a status column when the answer arrives,
using the same markers as the dashboard:

| Symbol | Color | Meaning |
|---|---|---|
| `+N` | green | N commits ahead of main |
| `-N` | yellow | N commits behind main |
| `N files` | red | N uncommitted changes |
| `[+A,-B]` | cyan | ahead/behind the tracked feature branch |
| `[+]` | orange | local commits with no remote branch yet |
| `·` | dim | clean |

Press `<c-s>` to hide or show the column. The preview shows the highlighted
checkout's branch and upstream, uncommitted changes, and recent commits.

### Finding workspaces

`:WinterWorkspaces` looks for `.winter/config.toml` under the configured
directories. It skips hidden directories, `node_modules` and `target`, and any
workspace inside another one. Configure it with:

```lua
workspaces = {
  dirs = { "~" }, -- where to look
  depth = 4,      -- how many levels below each directory a workspace may sit
},
```

### Session-aware switching

By default, winter.nvim only **loads** existing sessions — it never creates
them automatically. On selection, `switch_to(path, label)` runs:

1. **Save the current session** (only if `create_sessions = true` AND a session
   file for the current cwd already exists — conservative, never litters sessions
   for arbitrary directories).
2. **`:cd` into the target path** using the configured `cd_command`.
3. If a session file for `path` **exists**: `source` it to restore buffers and
   layout.
4. If **no session file** exists yet and `create_sessions = true`: create one
   with `mksession!` so future switches restore it.

Both `mksession!` and `source` are wrapped in `pcall` — on failure the plugin
degrades gracefully to the bare `:cd` with a WARN notification.

Set `use_sessions = false` to skip session loading entirely and only `:cd`.
Set `create_sessions = true` to have winter write sessions on every switch (so
future visits automatically restore your layout).

---

## Extending

`lua/winter/init.lua` is the composition root: it builds the clients of the winter
CLI and of git from the config and hands each feature what it needs. Features never
start a process themselves, so each one runs in the tests on fake clients.

```
lua/winter/
  init.lua, config.lua   public API and composition root; defaults and validation
  core/                  the outside world: process, cli (command spellings), git,
                         workspace (root discovery), session (switching directory)
  status/                the status document, and how a checkout's state is written
  ui/                    canvas, highlights, cursor, help, keeping global keys out
  dashboard/             controller (init), grid, navigation, search, services,
                         layout, view (windows), paint, keymaps, actions
  pickers/               worktrees and workspaces pickers
  diff.lua, tui.lua      codediff adapter; winter's own dashboard in a float
```

A new action is a function in `dashboard/actions.lua`, bound by name in
`default_keys` or in a user's `dashboard.keys`. A new feature is a module with an
`open(deps)` entry point, a function in `init.lua` that builds its deps, and a
`:Winter <feature>` subcommand in `plugin/winter.lua`.

See [context/patterns.md](./context/patterns.md) for the conventions every module follows.

---

## Health check

```vim
:checkhealth winter
```

Reports:

- **snacks.nvim** — whether `require("snacks")` succeeds
- **winter CLI** — whether the configured executable is on PATH and its version
- **codediff.nvim** — whether `paul-gross/codediff.nvim` is installed (required for `:WinterDiff` and dashboard quick-diffs) and whether its expected API functions (`diff_repos`, `diff_repos_uncommitted`, `next_hunk`, etc.) are present; a warning here means diff features will degrade gracefully to an error notify when invoked

---

## Development

### Formatting and linting

```bash
make lint       # stylua --check + luacheck
make fmt        # auto-format with stylua
```

Tools used:

- **[stylua](https://github.com/JohnnyMorganz/StyLua)** — Lua formatter. Config: `.stylua.toml` (120 col, 2-space indent, double quotes).
- **[luacheck](https://github.com/mpeterv/luacheck)** — Lua linter. Config: `.luacheckrc`.

### Tests

```bash
make deps       # clone mini.nvim into .tests/ (one-time)
make test       # run mini.test suite with headless Neovim
```

Tests are written with [mini.test](https://github.com/echasnovski/mini.nvim/blob/main/readmes/mini-test.md):

- `tests/unit/` — one spec per module of pure logic: command spellings and parsing,
  status cells, the grid, navigation, search, services, layout, diff specs, previews.
- `tests/component/` — the dashboard and the commands driven with real keys, on fake
  clients: windows and focus, search, actions and their configuration, services,
  events.
- `tests/support/` — shared fixtures (`fixtures.lua`), fake processes and clients
  that answer at once (`fakes.lua`), and a driver that opens the dashboard on them
  (`board.lua`). No spec starts a real process or reaches the network.

---

## License

Source-available under the Functional Source License 1.1 (FSL-1.1-ALv2). Each release converts to Apache License 2.0 two years after it ships. See LICENSE.
