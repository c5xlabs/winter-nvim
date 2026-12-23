# Verifying winter-nvim

The verification methods for a change to this repository.

## Commands

Run from the repository root.

| Method                       | Command                                             | Covers                                                                                                                                                                 |
| ---------------------------- | --------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `winter-nvim:unit-test`      | `make test`                                         | `tests/unit/`, a spec per module of pure logic: command spellings and parsing, status cells, the grid, navigation, search, services, layout, diff specs, previews      |
| `winter-nvim:component-test` | `make test`                                         | `tests/component/`, the dashboard and the commands driven with real keys on fake clients: windows and focus, search, actions and their configuration, services, events |
| `winter-nvim:lint`           | `make lint`                                         | Format, by [StyLua](https://github.com/JohnnyMorganz/StyLua) and `.stylua.toml`, and lint, by [luacheck](https://github.com/mpeterv/luacheck) and `.luacheckrc`        |
| `winter-nvim:help-tags`      | `nvim --headless -u NONE -c 'helptags doc' -c 'qa'` | `doc/winter.txt` builds its tags; a duplicate tag prints an error                                                                                                      |

`make test` fetches [mini.test](https://github.com/echasnovski/mini.nvim/blob/main/readmes/mini-test.md) into `.tests/`
the first time. `make lint` skips a tool that is not installed, so check that both ran. `make fmt` formats with StyLua.

[CI](../../.github/workflows/ci.yml) runs the tests, on stable and nightly Neovim, and both lint tools on every push and
pull request.

## Manual testing

### Pickers (`winter-nvim:manual-picker`)

Owed after changing a picker, since the specs cover only the logic behind them. In a Neovim with snacks.nvim, inside a
Winter workspace, open `:WinterWorktrees` and `:WinterWorkspaces`. A pass lists the items with their status, shows a
preview of the highlighted one, and switches to it on `<CR>`.

## Tools

No spec starts a real process or reaches the network. They stand on these, in `tests/support/`:

| Tool            | Use                                                                                |
| --------------- | ---------------------------------------------------------------------------------- |
| `tool:fakes`    | `fakes.lua`: a runner answering from canned routes, deferred replies included      |
| `tool:board`    | `board.lua`: opens the dashboard on fake clients and records what it asked of them |
| `tool:fixtures` | `fixtures.lua`: the status documents and other data the specs share                |
