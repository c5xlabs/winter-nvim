# winter.nvim — plugin patterns

The conventions every module follows. Read before adding a feature, an action or a seam.

## Layout

```
lua/winter/
  init.lua, config.lua   public API and composition root; defaults and validation
  core/                  the outside world: process, cli (command spellings), git,
                         workspace (root discovery), session (switching directory)
  status/                the status document, and how a checkout's state is written
  ui/                    canvas, highlights, cursor, help, keeping global keys out
  dashboard/             controller (init), sources, grid, navigation, search (with
                         fuzzy matching), services, layout, view (windows), paint,
                         keymaps, actions
  pickers/               worktrees and workspaces pickers
  diff.lua, tui.lua      codediff adapter; winter's own dashboard in a float
  health.lua             :checkhealth winter
plugin/winter.lua        guards and user commands
```

## Composition root and injected clients

`lua/winter/init.lua` builds the clients from the config — `winter.core.cli.new({ cmd, args })`
and `winter.core.git.new()` — and hands each feature a `deps` table: its config, its clients
and the capabilities it may use — functions such as opening a diff or switching to a worktree,
or the process runner itself for a feature that runs a command no client spells. The `deps`
builders in `init.lua` and the `winter.DashboardDeps` type own the set. A feature reaches the
editor's surroundings only through `deps`; nothing below `init.lua` reads
`require("winter").config` or starts a process other than through what it was given.

- Per-use global args (`:WinterDashboard --winter=PATH`) become a client built for that use.
- Tests build the same `deps` over fake clients (`tests/support/board.lua`).
- Exceptions, each an entry point of its own rather than a feature: `health.lua` reads the config and asks the CLI
  its version for `:checkhealth`, and `tui.lua` runs winter's terminal dashboard as a terminal job, which
  `winter.core.process` does not cover.

## The process seam

`winter.core.process.system(argv, { cwd }, on_exit)` is the one place a command runs (the terminal job and the health
check aside, above). The
clients take a `runner` of that shape and a `schedule` (default `vim.schedule`), so results
reach callers on the main loop. Tests pass a runner that answers from canned routes and a
`schedule` that runs at once, so a call's result is observable when it returns.

- `winter.core.cli` owns every command's spelling, Rust and Python (`--winter=PATH`), and the
  argv order `{ cmd, <global args...>, <subcommand...> }`. It turns output into values:
  `status` succeeds on any document, since the CLI exits 1 for a dirty workspace.
- `winter.core.git` runs read-only git with optional locks off, delivering nil on failure.

## Pure cores, thin shells

Logic that can be pure is: `status/` (document, cells), `dashboard/grid`, `navigation`,
`search`, `services`, `layout`, and the preview builders of the pickers and `diff`. They take
values and return values, and have unit specs. The shells — `dashboard/init` (controller),
`view` (windows), `paint` (extmarks), `keymaps` — wire them to Neovim and are covered by
component specs that press real keys.

## Open for extension

- Dashboard actions are a registry (`dashboard/actions.lua`): `fun(sel, ctx)`, bound by name in
  `default_keys`/`default_service_keys` or by a user's `dashboard.keys`/`service_keys`, which
  also take functions and `false`. Actions reach the dashboard only through `ctx`.
- A new feature is a module with an `open(deps)` entry point, a function in `init.lua` that builds
  its `deps`, and a `:Winter <feature>` subcommand in `plugin/winter.lua`.
- Tunables live in `config.lua` with defaults and validation, and are passed down: refresh
  intervals, column widths, the services pane's size and placement, shading, title.

## Degrade, don't error

An absent optional dependency or a failed command is a notification, never an exception:
missing codediff, snacks or CLI; an unreadable workspace; a failed service command. Calls
that touch windows and buffers the plugin does not own are wrapped in `pcall`.

## Events

A feature that other configuration reacts to announces itself with `User Winter<Feature>*`
autocmds, and no feature changes anything outside its own windows. The events and their
payloads are listed in the module header that fires them, and for users in
`doc/winter.txt` (`winter-dashboard-events`).

## Root discovery

`winter.core.workspace.find_root_from_context()`: a workspace pinned to the current buffer
first, while the working directory stays inside it; then the nearest ancestor of the
buffer's file — else of the working directory — that holds `.winter/config.toml`. Services
leave a bare `.winter/` in environments, which does not count.

## CLI contract

The fields the plugin reads are listed where they are read: the status document's in `winter.status.document`, the
worktrees list's and the services document's in `winter.core.cli`. `winter workspace context status` documents the
status contract; a Python tree's `winter ws status` has the same fields. Re-verify those lists when the CLI schema changes.

## README and help

The README is the front page: what the plugin does, how to install it, and a first use. `doc/winter.txt` is the
reference, written by hand: every command, key, option, event, status color and Lua function, and where the data
comes from. A change to any of those updates the help in the same commit, and the README only when it says something
about it.
