<h1 align="center">winter.nvim</h1>

<p align="center">Your whole Winter workspace, inside Neovim</p>

<p align="center">
  <a href="https://github.com/user-attachments/assets/27d824b9-5773-4ac1-854b-e439538e38ab"><img src="https://github.com/user-attachments/assets/94d2dff4-f37e-476e-8fac-e5bf01f4b632" alt="A tour of winter.nvim: search the dashboard for a worktree, step through one diff of a fix across two repositories, start and stop services, open Winter's own dashboard, and jump to a worktree from the picker. Opens the video." width="840"></a>
  <br><a href="https://github.com/user-attachments/assets/27d824b9-5773-4ac1-854b-e439538e38ab">▶ Watch the video</a>
</p>

winter.nvim brings a [Winter](https://github.com/c5xlabs/winter) workspace into Neovim. One dashboard shows every
worktree in every environment, with its git state and the services running beside it. Find any of them in a few keys,
switch to it, or open one diff of everything a feature changes across your repositories.

📚 **Documentation:** <https://paul-gross.github.io/winter-docs/ecosystem/winter-nvim/>

## ✨ Features

- **Dashboard**: the state of every repository in every environment at a glance, in a float or a tab of its own, kept up
  to date while it is open
- **Search that jumps**: type parts of an environment and a repository, and `betacontext` lands on `beta/winter-context`
- **Services**: see what is running in each environment, and start, stop, or restart it from the same screen
- **One diff per feature**: everything an environment changes across its repositories, in a single view, whether
  committed or still in progress
- **Worktrees picker**: fuzzy-find any worktree or standalone repository, with its git status and recent commits
- **Workspaces picker**: find every Winter workspace on your machine, with a small dashboard of each as the preview
- **Session-aware switching**: moving to a worktree restores the Neovim session saved for it, if there is one; it can
  save them for you too
- **Yours to change**: remap any dashboard action, bind your own functions, and react to events from your config

## 🚀 Installation

winter.nvim needs:

- Neovim 0.10 or newer
- The [`winter`](https://github.com/c5xlabs/winter#-installation) CLI on your `PATH`
- [snacks.nvim](https://github.com/folke/snacks.nvim)
- [paul-gross/codediff.nvim](https://github.com/paul-gross/codediff.nvim), only if you want diffs

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "c5xlabs/winter-nvim",
  dependencies = {
    "folke/snacks.nvim",
    "paul-gross/codediff.nvim", -- optional, for diffs
  },
  opts = {},
  keys = {
    { "<leader>fd", "<cmd>WinterDashboard<cr>", desc = "Winter: dashboard" },
    { "<leader>fw", "<cmd>WinterWorktrees<cr>", desc = "Winter: find worktree" },
  },
}
```

`:help winter-installation` has the same for packer.nvim. Run `:checkhealth winter` to check the installation.

## 🏔️ Quick start

Open Neovim anywhere inside a Winter workspace and run `:WinterDashboard`. Move around with `h` `j` `k` `l`, or press
`/` and type to search. Press `<CR>` to switch to the selected worktree, `d` to see its diff, and `?` for every other
key.

## ⚙️ Configuration

Every option has a default. A few you may want to change:

```lua
opts = {
  dashboard = { position = "tab" },                      -- a tab instead of a float
  diff = { mode = "uncommitted" },                       -- what a plain :WinterDiff shows; "branch" by default
  workspaces = { dirs = { "~/projects" }, depth = 3 },   -- where :WinterWorkspaces looks; your home directory by default
  create_sessions = true,                                -- save a session on switching, not only restore one
}
```

`:help winter-config` lists them all.

## ⌨️ Usage

| Command             | What it does                                                                                                      |
| ------------------- | ----------------------------------------------------------------------------------------------------------------- |
| `:WinterDashboard`  | Open or close the dashboard                                                                                       |
| `:WinterWorktrees`  | Find a worktree or standalone repository and switch to it                                                         |
| `:WinterWorkspaces` | Find a Winter workspace and switch to it                                                                          |
| `:WinterDiff beta`  | Show what environment `beta` has committed in all its repositories; `:WinterDiff! beta` shows what is uncommitted |
| `:Winter tui`       | Open Winter's own terminal dashboard in a float                                                                   |

`:help winter` is the full reference: every command, key, option, and event, and the Lua API.

## Contributing

winter.nvim is built by its maintainers and the agents they run. Ideas and suggestions are very welcome.
[CONTRIBUTING.md](./CONTRIBUTING.md) says how a change lands here.

## License

Source-available under the Functional Source License 1.1 (FSL-1.1-ALv2). Each version converts to Apache License 2.0 two
years after it is made available. See [LICENSE](./LICENSE).
