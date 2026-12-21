# Contributing to winter.nvim

Commit format, issue footers and delivery follow the workspace's contributing conventions. This file routes to what is
particular to this repository.

## Read before changing

| File                                                                           | Read when…                                                                   |
| ------------------------------------------------------------------------------ | ---------------------------------------------------------------------------- |
| [context/patterns.md](./context/patterns.md)                                   | …adding a feature, an action, a config option or a seam to the outside world |
| [context/dashboard-layout-decision.md](./context/dashboard-layout-decision.md) | …changing how the dashboard's panes look, move, take focus or close          |

## Verifying a change

| Method      | Command     | Covers                                                                              |
| ----------- | ----------- | ----------------------------------------------------------------------------------- |
| Specs       | `make test` | `tests/unit/` (pure modules) and `tests/component/` (dashboard and commands by key) |
| Format/lint | `make lint` | stylua and luacheck, when installed                                                 |

The component specs drive the dashboard on fake clients (`tests/support/`), so no spec starts a process. The pickers
need a real snacks.nvim and are not covered by specs: open `:WinterWorktrees` and `:WinterWorkspaces` in a Neovim that
has it after changing them.
