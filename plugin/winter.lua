-- Guard against double-loading
if vim.g.loaded_winter then
  return
end
vim.g.loaded_winter = true

-- Require Neovim 0.10+ (vim.system, used in cli.run_async, requires 0.10)
if vim.fn.has("nvim-0.10") == 0 then
  vim.notify("winter.nvim requires Neovim >= 0.10. Please upgrade your Neovim installation.", vim.log.levels.ERROR)
  return
end

---Arguments given to a command, as global winter args for that use.
---@param args string[]
---@return { winter_args: string[] }|nil
local function invocation(args)
  return #args > 0 and { winter_args = args } or nil
end

---Read the arguments of a diff: an environment, `--repo <name>`, then global winter args.
---@param args string[]
---@return { env?: string, repo?: string, winter_args?: string[] }
local function diff_args(args)
  local opts, rest, i = {}, {}, 1
  while i <= #args do
    if args[i] == "--repo" then
      i = i + 1
      opts.repo = args[i]
    elseif not opts.env then
      opts.env = args[i]
    else
      rest[#rest + 1] = args[i]
    end
    i = i + 1
  end
  opts.winter_args = #rest > 0 and rest or nil
  return opts
end

-- The subcommands of :Winter. Each gets the arguments after its name.
local subcommands = {
  worktrees = function(args)
    require("winter").worktrees(invocation(args))
  end,
  diff = function(args)
    require("winter").diff(diff_args(args))
  end,
  dashboard = function(args)
    require("winter").dashboard(invocation(args))
  end,
  tui = function(args)
    require("winter").tui(invocation(args))
  end,
  workspaces = function()
    require("winter").workspaces()
  end,
  refresh = function()
    require("winter").dashboard_refresh()
  end,
}

-- :WinterWorktrees [winter-args...]
-- Opens the worktrees picker. Any args passed to the command are used as the
-- global winter args for that invocation (overriding config.winter_args).
-- Example: :WinterWorktrees --winter=/home/me/ws/alpha/winter
vim.api.nvim_create_user_command("WinterWorktrees", function(cmd_opts)
  require("winter").worktrees(invocation(cmd_opts.fargs))
end, {
  nargs = "*",
  desc = "Open the winter worktrees picker (optional: pass global winter args)",
})

-- :WinterWorkspaces
-- Opens the workspaces picker (see config.workspaces for where it looks).
vim.api.nvim_create_user_command("WinterWorkspaces", function()
  require("winter").workspaces()
end, {
  desc = "Find a winter workspace",
})

-- :WinterDiff[!] [env] [--repo <name>] [winter-args...]
-- Opens the cross-repo feature diff for ENV (default "alpha") using codediff.nvim.
-- With no bang: branch diff (HEAD vs origin/<main_branch>).
-- With bang (:WinterDiff!): uncommitted working-tree changes (staged+unstaged+conflicts).
-- --repo <name>: limit diff to a single repo worktree within the env.
-- Any remaining args after parsing are passed as global winter args for this
-- invocation, overriding config.winter_args (e.g. to target a dev CLI build).
vim.api.nvim_create_user_command("WinterDiff", function(cmd_opts)
  local opts = diff_args(cmd_opts.fargs)
  -- The bang asks for uncommitted changes; otherwise config.diff.mode decides.
  opts.mode = cmd_opts.bang and "uncommitted" or nil
  require("winter").diff(opts)
end, {
  nargs = "*",
  bang = true,
  desc = "Open the cross-repo feature diff via codediff (! = uncommitted; optional: env [--repo <name>] [winter-args...])",
})

-- :WinterDashboard [winter-args...]
-- Toggles the persistent workspace status dashboard. Any args are forwarded as
-- global winter args for this invocation (e.g. to target a dev CLI build).
vim.api.nvim_create_user_command("WinterDashboard", function(cmd_opts)
  require("winter").dashboard(invocation(cmd_opts.fargs))
end, {
  nargs = "*",
  desc = "Toggle the winter workspace status dashboard",
})

-- :WinterRefresh
-- Refreshes the dashboard if it is currently open. No-op (with a notification)
-- when the dashboard is not open.
vim.api.nvim_create_user_command("WinterRefresh", function()
  if not require("winter.dashboard").is_open() then
    return vim.notify("winter.nvim: dashboard is not open", vim.log.levels.INFO)
  end
  require("winter").dashboard_refresh()
end, {
  nargs = 0,
  desc = "Refresh the winter workspace status dashboard (no-op if not open)",
})

-- :Winter [subcommand] [winter-args...]
-- Umbrella dispatcher. With no args defaults to worktrees.
-- :Winter worktrees [args...]  → worktrees picker
-- :Winter <Tab>                → completes available subcommands
vim.api.nvim_create_user_command("Winter", function(cmd_opts)
  local args = cmd_opts.fargs

  -- No args: default to worktrees.
  if #args == 0 then
    require("winter").worktrees()
    return
  end

  local subcmd = args[1]
  local rest = {}
  for i = 2, #args do
    rest[#rest + 1] = args[i]
  end

  local handler = subcommands[subcmd]
  if handler then
    handler(rest)
  else
    local available = {}
    for name, _ in pairs(subcommands) do
      available[#available + 1] = name
    end
    table.sort(available)
    vim.notify(
      ("winter.nvim: unknown subcommand %q. Available: %s"):format(subcmd, table.concat(available, ", ")),
      vim.log.levels.ERROR
    )
  end
end, {
  nargs = "*",
  desc = "Winter integration: :Winter [worktrees] [winter-args...]",
  complete = function(arg_lead, cmd_line, _)
    -- Complete subcommand names on the first positional argument.
    local parts = vim.split(vim.trim(cmd_line), "%s+")
    -- parts[1] is "Winter", parts[2] is the subcommand being typed.
    if #parts <= 2 then
      local names = {}
      for name, _ in pairs(subcommands) do
        if name:sub(1, #arg_lead) == arg_lead then
          names[#names + 1] = name
        end
      end
      table.sort(names)
      return names
    end
    return {}
  end,
})
