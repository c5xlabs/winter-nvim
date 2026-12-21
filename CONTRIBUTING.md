# Contributing to winter.nvim

Commit format, issue footers and delivery follow the workspace's contributing conventions. This file routes to what is
particular to this repository.

## Read before changing

| File                                                           | Read when…                                                                   |
| -------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| [context/patterns.md](./context/patterns.md)                   | …adding a feature, an action, a config option or a seam to the outside world |
| [context/dashboard-windows.md](./context/dashboard-windows.md) | …changing how the dashboard's panes look, move, take focus or close          |

## Verifying a change

### Commands

| Id                           | Command     | Covers                                                              |
| ---------------------------- | ----------- | ------------------------------------------------------------------- |
| `winter-nvim:unit-test`      | `make test` | `tests/unit/`: the pure modules — status, grid, layout, search, CLI |
| `winter-nvim:component-test` | `make test` | `tests/component/`: the dashboard and the commands, driven by keys  |
| `winter-nvim:lint`           | `make lint` | stylua and luacheck, when installed                                 |

### Manual testing

| Id                          | How                                                                                                                                                                                               |
| --------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `winter-nvim:manual-picker` | In a Neovim with snacks.nvim and a winter workspace, open `:WinterWorktrees` and `:WinterWorkspaces`: items list with status, previews show, `<CR>` switches. The specs do not cover the pickers. |

### Tools

| Tool                      | Use                                                                                           |
| ------------------------- | --------------------------------------------------------------------------------------------- |
| `tests/support/fakes.lua` | A runner answering from canned routes, deferred replies included, so no spec starts a process |
| `tests/support/board.lua` | Opens the dashboard on fake clients and records what it asked of them                         |
