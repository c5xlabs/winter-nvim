---@mod winter.diff A feature's changes across repos, through codediff.nvim
---@brief [[
--- Resolves the worktrees of an environment from the status document, and hands
--- them to codediff.nvim (paul-gross/codediff.nvim), which opens its explorer in a
--- new tab with its own navigation. No diff text passes through here.
---
---   :WinterDiff[!] [env] [--repo <name>]   open a diff (! = uncommitted)
---
--- Modes:
---   branch       HEAD against `origin/<main_branch>` of each repo, or against
---                `opts.base` (e.g. "origin/master", "HEAD~1")
---   uncommitted  the working tree: staged, unstaged and conflicts
---   staged       the same explorer, which groups staged changes on their own:
---                codediff has no multi-repo view of staged changes alone
---
--- Without codediff, opening a diff notifies an error and does nothing else.
---@brief ]]

local M = {}

local VALID_MODES = { branch = true, uncommitted = true, staged = true }

---codediff, or a notification that it is missing.
---@return table|nil
local function load_codediff()
  local ok, codediff = pcall(require, "codediff")
  if not ok then
    vim.notify(
      "winter.diff: codediff not found. Install paul-gross/codediff.nvim to use :WinterDiff.",
      vim.log.levels.ERROR
    )
    return nil
  end
  return codediff
end

---@class winter.DiffWorktree
---@field root string
---@field label string
---@field main_branch string

---The worktrees of an environment that exist on disk, optionally one repo's.
---@param status table
---@param opts { env: string, repo?: string, workspace_root: string }
---@param exists? fun(path: string): boolean defaults to a directory check
---@return winter.DiffWorktree[]
function M.worktrees(status, opts, exists)
  exists = exists or function(path)
    return vim.fn.isdirectory(path) == 1
  end
  local found = {}
  for _, env in ipairs(status.environments or {}) do
    for _, worktree in ipairs(env.name == opts.env and env.worktrees or {}) do
      local repo = worktree.repo or "?"
      local root = opts.workspace_root .. "/" .. opts.env .. "/" .. repo
      if (not opts.repo or repo == opts.repo) and exists(root) then
        found[#found + 1] =
          { root = root, label = opts.env .. "/" .. repo, main_branch = worktree.main_branch or "master" }
      end
    end
  end
  return found
end

---codediff's specs of a branch diff: `{ root, base, target, label }` each.
---@param worktrees winter.DiffWorktree[]
---@param base? string over `origin/<main_branch>`
---@return { root: string, base: string, target: string, label: string }[]
function M.branch_specs(worktrees, base)
  return vim.tbl_map(function(worktree)
    return {
      root = worktree.root,
      base = base or ("origin/" .. worktree.main_branch),
      target = "HEAD",
      label = worktree.label,
    }
  end, worktrees)
end

---codediff's roots of a working-tree diff: `{ root, label }` each.
---@param worktrees winter.DiffWorktree[]
---@return { root: string, label: string }[]
function M.uncommitted_roots(worktrees)
  return vim.tbl_map(function(worktree)
    return { root = worktree.root, label = worktree.label }
  end, worktrees)
end

---@class winter.DiffRequest
---@field env string
---@field repo? string
---@field mode string
---@field base? string
---@field root string workspace root

---Hand an environment's diff to codediff, and fire `User WinterDiffOpened`.
---@param codediff table
---@param status table
---@param request winter.DiffRequest
---@param layout? string codediff's layout
local function dispatch(codediff, status, request, layout)
  local worktrees = M.worktrees(status, { env = request.env, repo = request.repo, workspace_root = request.root })
  if #worktrees == 0 then
    vim.notify(("winter.diff: no worktree dirs found for env %q"):format(request.env), vim.log.levels.INFO)
    return
  end
  local codediff_opts = { layout = layout }
  local ok, err
  if request.mode == "branch" then
    ok, err = pcall(codediff.diff_repos, M.branch_specs(worktrees, request.base), codediff_opts)
  else
    ok, err = pcall(codediff.diff_repos_uncommitted, M.uncommitted_roots(worktrees), codediff_opts)
  end
  if not ok then
    vim.notify(("winter.diff: codediff failed: %s"):format(tostring(err)), vim.log.levels.ERROR)
    return
  end
  vim.api.nvim_exec_autocmds("User", {
    pattern = "WinterDiffOpened",
    data = { env = request.env, repo = request.repo, mode = request.mode },
  })
end

---Open the diff of an environment.
---@param deps { config: Winter.Config, cli: winter.Cli, find_root: fun(): string|nil }
---@param opts? { env?: string, repo?: string, mode?: string, base?: string, status?: table, root?: string } env defaults to "alpha", mode to `config.diff.mode`; `status` and `root` save reading them again
function M.open(deps, opts)
  opts = opts or {}
  local cfg = deps.config
  local request = {
    env = opts.env or "alpha",
    repo = opts.repo,
    mode = opts.mode or cfg.diff.mode or "branch",
    base = opts.base,
    root = opts.root or deps.find_root(),
  }
  if not VALID_MODES[request.mode] then
    vim.notify(
      ("winter.diff: invalid mode %q (use branch|uncommitted|staged)"):format(request.mode),
      vim.log.levels.ERROR
    )
    return
  end
  local codediff = load_codediff()
  if not codediff then
    return
  end
  if not request.root then
    vim.notify("winter.diff: not inside a winter workspace", vim.log.levels.ERROR)
    return
  end
  if opts.status then
    return vim.schedule(function()
      dispatch(codediff, opts.status, request, cfg.diff.layout)
    end)
  end
  deps.cli:status(request.root, function(status, err)
    if not status then
      vim.notify("winter.diff: " .. (err or "no status"), vim.log.levels.ERROR)
      return
    end
    dispatch(codediff, status, request, cfg.diff.layout)
  end)
end

---Open the diff of one checkout outside the environments.
---@param cfg Winter.Config
---@param path string
---@param label string
---@param mode string "branch"|"uncommitted"|"staged"
---@param base string base revision of a branch diff, always given: a checkout outside
--- the environments has no main branch in the status document
function M.open_checkout(cfg, path, label, mode, base)
  local codediff = load_codediff()
  if not codediff then
    return
  end
  local worktree = { { root = path, label = label } }
  local ok, err
  if mode == "branch" then
    ok, err = pcall(codediff.diff_repos, M.branch_specs(worktree, base), { layout = cfg.diff.layout })
  else
    ok, err = pcall(codediff.diff_repos_uncommitted, M.uncommitted_roots(worktree), { layout = cfg.diff.layout })
  end
  if not ok then
    vim.notify(("winter.diff: codediff failed: %s"):format(tostring(err)), vim.log.levels.ERROR)
  end
end

return M
