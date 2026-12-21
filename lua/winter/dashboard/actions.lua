---@mod winter.dashboard.actions What the dashboard's keys do
---@brief [[
--- An action is `fun(sel, ctx)`. `config.dashboard.keys` maps a key of the grid to an
--- action's name, to a function of the same shape, or to `false` to unmap it, and
--- `config.dashboard.service_keys` does the same in the services pane, where `sel`
--- is the selected scope or service. Actions reach the editor only through `ctx`.
---@brief ]]

local M = {}

---@class winter.Selection What is selected in the grid.
---@field kind "env"|"repo"|"worktree"|"standalone"
---@field env string|nil
---@field repo string|nil
---@field label string e.g. "alpha/winter"
---@field path string|nil directory of the checkout or environment

---@class winter.ActionContext
---@field cfg Winter.Config
---@field root string workspace root
---@field status table the status document on screen
---@field close fun() close the dashboard
---@field refresh fun() read everything again
---@field find fun(delta: integer) the next (1) or previous (-1) match
---@field advance fun(delta: integer) the next or previous match, or row without a search
---@field search fun(fresh?: boolean) go to the search box; `fresh` clears it first
---@field rows fun(direction: integer, distance: "one"|"half"|"all") move down (1) or up (-1)
---@field scroll_services fun(direction: integer)
---@field maximize fun() toggle the full size
---@field toggle_services fun() hide or show the services
---@field history fun(delta: integer) an older (-1) or newer (1) search
---@field help fun() toggle the list of keys
---@field switch_to fun(path: string, label: string) change directory, restoring a session
---@field diff fun(opts: table) open a diff of an environment, as `winter.diff.open`
---@field diff_checkout fun(path: string, label: string, mode: string, base: string) open a diff of one checkout
---@field pick fun(source: string, opts: table) open a snacks picker
---@field tui fun() open winter's own dashboard, which leads back here
---@field service fun(verb: "up"|"down"|"restart", target: winter.ServiceTarget) act on services

---@type table<string, string>
M.default_keys = {
  ["<cr>"] = "open",
  o = "open",
  ["<2-leftmouse>"] = "open",
  d = "diff",
  D = "diff_env",
  a = "diff_main",
  A = "diff_env_main",
  s = "diff_master",
  S = "diff_env_master",
  e = "diff_previous",
  E = "diff_env_previous",
  f = "files",
  gr = "grep",
  gl = "log",
  y = "yank",
  r = "refresh",
  T = "tui",
  q = "close",
  ["<esc>"] = "close",
  ["/"] = "new_search",
  i = "search",
  ["<tab>"] = "next",
  ["<c-tab>"] = "next",
  ["<s-tab>"] = "previous",
  ["<c-s-tab>"] = "previous",
  ["<c-n>"] = "next_match",
  n = "next_match",
  ["<c-s-n>"] = "previous_match",
  ["<c-p>"] = "previous_match",
  N = "previous_match",
  ["<c-e>"] = "row_down",
  ["<c-y>"] = "row_up",
  ["<c-d>"] = "half_page_down",
  ["<c-u>"] = "half_page_up",
  gg = "first_row",
  G = "last_row",
  ["<c-f>"] = "services_down",
  ["<c-b>"] = "services_up",
  ["<a-m>"] = "maximize",
  ["<a-p>"] = "toggle_services",
  ["<c-up>"] = "older_search",
  ["<c-down>"] = "newer_search",
  ["?"] = "help",
  ["<c-/>"] = "help",
  -- How terminals send Ctrl-/.
  ["<c-_>"] = "help",
  ["<c-s-/>"] = "help",
  ["<c-s-?>"] = "help",
}

---@type table<string, string>
M.default_service_keys = {
  u = "service_up",
  d = "service_down",
  r = "service_restart",
  R = "service_restart",
}

-- Every action, by name. Add to it to name an action of your own in the keys.
local A = {}
M.actions = A

-- Actions that act on the selection, and do nothing without one. A function of your
-- own counts as one of these.
M.on_selection = {
  open = true,
  diff = true,
  diff_env = true,
  diff_main = true,
  diff_env_main = true,
  diff_master = true,
  diff_env_master = true,
  diff_previous = true,
  diff_env_previous = true,
  files = true,
  grep = true,
  log = true,
  yank = true,
}

local function warn(message)
  vim.notify("winter.nvim: " .. message, vim.log.levels.WARN)
end

---Change directory to the selection.
function A.open(sel, ctx)
  if not sel.path then
    return warn("no directory known for " .. sel.label)
  end
  -- Close first: the switch may restore a session, which belongs to the window behind.
  ctx.close()
  ctx.switch_to(sel.path, sel.label)
end

---The base a checkout outside the environments is diffed against, without one given:
--- a source checkout's main branch, as its worktrees report it; otherwise, having no
--- main branch to go by, the branch it tracks.
---@param sel winter.Selection
---@param status table
---@return string
local function checkout_base(sel, status)
  if sel.kind == "repo" then
    for _, env in ipairs(status and status.environments or {}) do
      for _, worktree in ipairs(env.worktrees or {}) do
        if worktree.repo == sel.repo and worktree.main_branch then
          return "origin/" .. worktree.main_branch
        end
      end
    end
  end
  return "@{upstream}"
end

---A diff of the selection.
---@param whole_env boolean every repo of the environment
---@param mode? string defaults to `config.diff.mode`
---@param base? string defaults to each repo's main branch
---@return fun(sel: winter.Selection, ctx: winter.ActionContext)
function M.diff(whole_env, mode, base)
  return function(sel, ctx)
    local diff_mode = mode or ctx.cfg.diff.mode or "branch"
    if sel.env then
      ctx.diff({
        env = sel.env,
        repo = not whole_env and sel.repo or nil,
        mode = diff_mode,
        base = base,
        status = ctx.status,
        root = ctx.root,
      })
    elseif whole_env then
      warn("not in an environment")
    elseif sel.path then
      ctx.diff_checkout(sel.path, sel.label, diff_mode, base or checkout_base(sel, ctx.status))
    end
  end
end

A.diff = M.diff(false)
A.diff_env = M.diff(true)
A.diff_main = M.diff(false, "branch")
A.diff_env_main = M.diff(true, "branch")
A.diff_master = M.diff(false, "branch", "origin/master")
A.diff_env_master = M.diff(true, "branch", "origin/master")
A.diff_previous = M.diff(false, "branch", "HEAD~1")
A.diff_env_previous = M.diff(true, "branch", "HEAD~1")

---A snacks picker over the selection. An environment is searched through its
--- worktrees: the workspace repo ignores the environment directory itself.
---@param source string
---@return fun(sel: winter.Selection, ctx: winter.ActionContext)
local function pick(source)
  return function(sel, ctx)
    if not sel.path then
      return warn("no directory known for " .. sel.label)
    end
    local opts = { cwd = sel.path, title = sel.label }
    if sel.kind == "env" then
      opts.dirs = {}
      for _, env in ipairs(ctx.status.environments or {}) do
        for _, worktree in ipairs(env.name == sel.env and env.worktrees or {}) do
          opts.dirs[#opts.dirs + 1] = sel.path .. "/" .. worktree.repo
        end
      end
    end
    ctx.close()
    ctx.pick(source, opts)
  end
end

A.files = pick("files")
A.grep = pick("grep")

function A.log(sel, ctx)
  if sel.kind == "env" or not sel.path then
    return warn("select a repo to see its log")
  end
  ctx.close()
  ctx.pick("git_log", { cwd = sel.path, title = sel.label })
end

function A.yank(sel)
  if sel.path then
    vim.fn.setreg(vim.v.register, sel.path)
    vim.api.nvim_echo({ { "yanked ", "Comment" }, { sel.path, "Directory" } }, false, {})
  end
end

---An action that calls one function of `ctx` with fixed arguments.
---@param name string
---@param ... any
---@return fun(sel: any, ctx: winter.ActionContext)
local function call(name, ...)
  local args = { ... }
  return function(_, ctx)
    ctx[name](unpack(args))
  end
end

A.search = call("search")
A.new_search = call("search", true)
A.next = call("advance", 1)
A.previous = call("advance", -1)
A.next_match = call("find", 1)
A.previous_match = call("find", -1)
A.row_down = call("rows", 1, "one")
A.row_up = call("rows", -1, "one")
A.half_page_down = call("rows", 1, "half")
A.half_page_up = call("rows", -1, "half")
A.first_row = call("rows", -1, "all")
A.services_down = call("scroll_services", 1)
A.services_up = call("scroll_services", -1)
A.maximize = call("maximize")
A.toggle_services = call("toggle_services")
A.older_search = call("history", -1)
A.newer_search = call("history", 1)
A.help = call("help")
A.refresh = call("refresh")
A.close = call("close")
A.tui = call("tui")

---The last row, or with a count of 1 the first, as `1G` is in a file.
function A.last_row(_, ctx)
  ctx.rows(vim.v.count == 1 and -1 or 1, "all")
end

A.service_up = function(target, ctx)
  ctx.service("up", target)
end
A.service_down = function(target, ctx)
  ctx.service("down", target)
end
A.service_restart = function(target, ctx)
  ctx.service("restart", target)
end

---Resolve a key's binding to a function: an action's name, or a function itself.
---@param binding string|false|function
---@return function|nil fn
---@return string|nil err why it cannot be bound
function M.resolve(binding)
  if type(binding) == "function" then
    return binding
  elseif type(binding) == "string" and A[binding] then
    return A[binding]
  elseif binding == false then
    return nil
  end
  return nil, ("unknown dashboard action %q"):format(tostring(binding))
end

return M
