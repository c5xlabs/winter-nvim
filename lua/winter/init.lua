---@mod winter winter.nvim — Neovim integration for winter workspaces
---@brief [[
--- The public API, and the composition root: the clients of the winter CLI and of
--- git are built here, from the config, and handed to the features. A feature reaches
--- the outside world only through what it is given.
---
---   Workspaces picker  every winter workspace on the machine, with a preview
---   Worktrees picker   every worktree and standalone, with their git status
---   Dashboard          the status of every checkout, and the services
---   Diff               a feature's changes across repos, through codediff.nvim
---   TUI                winter's own terminal dashboard, in a float
---
--- Requires Neovim >= 0.10, folke/snacks.nvim and the winter CLI;
--- paul-gross/codediff.nvim for diffs.
---@brief ]]

local config_module = require("winter.config")

---@class Winter
local M = {}

---@type Winter.Config
M.config = vim.deepcopy(config_module.defaults)

---@class winter.InvocationOpts
---@field winter_args? string[] global winter args for this use, over `config.winter_args`

---Set up winter.nvim. Options are deep-merged over the defaults.
---@param opts? Winter.Config
---@usage [[
--- require("winter").setup({
---   dashboard = { position = "tab" },
---   diff = { mode = "uncommitted" },
---   -- A winter source tree instead of the installed CLI:
---   winter_args = { "--winter=/home/me/ws/alpha/winter" },
--- })
---@usage ]]
function M.setup(opts)
  opts = opts or {}
  config_module.validate(opts)
  M.config = vim.tbl_deep_extend("force", vim.deepcopy(config_module.defaults), opts)
  if M.config.keymaps.open then
    vim.keymap.set("n", M.config.keymaps.open, function()
      M.worktrees()
    end, { desc = "Winter: find workspace worktree" })
  end
end

---The clients for one use.
---@param opts? winter.InvocationOpts
---@return { cli: winter.Cli, git: winter.Git }
function M.clients(opts)
  return {
    cli = require("winter.core.cli").new({
      cmd = M.config.winter_cmd,
      args = (opts and opts.winter_args) or M.config.winter_args,
    }),
    git = require("winter.core.git").new(),
  }
end

---What the diff and the terminal dashboard are given.
---@param clients { cli: winter.Cli }
---@return { config: Winter.Config, cli: winter.Cli, find_root: fun(): string|nil }
function M.feature_deps(clients)
  return {
    config = M.config,
    cli = clients.cli,
    find_root = require("winter.core.workspace").find_root_from_context,
  }
end

---Switch Neovim into `path`, loading its session when there is one.
---@param path string absolute path of the worktree or checkout
---@param label? string for the notification; defaults to the path
---@param workspace_root? string the workspace `path` belongs to, which then stays the
--- context of the current buffer
function M.switch_to(path, label, workspace_root)
  -- winter's own dashboard can ask for a switch from its float.
  require("winter.tui").close()
  require("winter.core.session").switch_to(path, label or path, {
    use_sessions = M.config.use_sessions,
    create_sessions = M.config.create_sessions,
    session_dir = M.config.session_dir,
    cd_command = M.config.cd_command,
  })
  if workspace_root then
    require("winter.core.workspace").pin(workspace_root)
  end
end

---Open a snacks picker.
---@param source string
---@param opts table
local function pick(source, opts)
  require("snacks").picker[source](opts)
end

---What the dashboard is given.
---@param opts? winter.InvocationOpts
---@return winter.DashboardDeps
function M.dashboard_deps(opts)
  local clients = M.clients(opts)
  return {
    config = M.config,
    cli = clients.cli,
    git = clients.git,
    find_root = require("winter.core.workspace").find_root_from_context,
    switch_to = M.switch_to,
    diff = function(diff_opts)
      require("winter.diff").open(M.feature_deps(clients), diff_opts)
    end,
    diff_checkout = function(path, label, mode, base)
      require("winter.diff").open_checkout(M.config, path, label, mode, base)
    end,
    pick = pick,
    tui = function(on_quit)
      require("winter.tui").open(M.feature_deps(clients), { on_quit = on_quit })
    end,
  }
end

---Open the worktrees picker: every worktree and standalone of this workspace.
---@param opts? winter.InvocationOpts
function M.worktrees(opts)
  local clients = M.clients(opts)
  require("winter.pickers.worktrees").open({
    config = M.config,
    cli = clients.cli,
    git = clients.git,
    find_root = require("winter.core.workspace").find_root_from_context,
    switch_to = M.switch_to,
  })
end

---Open the workspaces picker: every winter workspace under `workspaces.dirs`.
function M.workspaces()
  local clients = M.clients()
  require("winter.pickers.workspaces").open({
    config = M.config,
    cli = clients.cli,
    git = clients.git,
    runner = require("winter.core.process").system,
    switch_to = M.switch_to,
  })
end

---Open the cross-repo diff of an environment.
---@param opts? { env?: string, repo?: string, mode?: string, base?: string, winter_args?: string[] }
function M.diff(opts)
  require("winter.diff").open(M.feature_deps(M.clients(opts)), opts)
end

---Toggle the dashboard.
---@param opts? winter.InvocationOpts
function M.dashboard(opts)
  require("winter.dashboard").open(M.dashboard_deps(opts))
end

---Toggle winter's own terminal dashboard in a float.
---@param opts? winter.InvocationOpts
function M.tui(opts)
  require("winter.tui").open(M.feature_deps(M.clients(opts)))
end

---Read the dashboard's status again; nothing when it is closed. Fires
--- `User WinterDashboardRefreshed` once drawn.
function M.dashboard_refresh()
  require("winter.dashboard").refresh()
end

---What the dashboard has selected, or nil before its first render.
---@return winter.Selection|nil
function M.dashboard_selection()
  return require("winter.dashboard").get_selection()
end

---Diff the dashboard's selection: its repo, or its whole environment.
---@param opts? { scope?: "repo"|"env", mode?: "branch"|"uncommitted"|"staged" }
function M.dashboard_diff(opts)
  if not require("winter.dashboard").diff_selection(opts) then
    vim.notify("winter.nvim: nothing selected in an open dashboard", vim.log.levels.WARN)
  end
end

---@deprecated Use `worktrees()`.
---@param opts? winter.InvocationOpts
function M.open(opts)
  M.worktrees(opts)
end

return M
