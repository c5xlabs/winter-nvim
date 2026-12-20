---@mod winter.actions What the dashboard's keys do
---@brief [[
--- Each action is `fun(sel, ctx)`. `config.dashboard.keys` maps a key to one of
--- these names, to a function of the same shape, or to `false` to unmap it.
---@brief ]]

---@class winter.Selection What the dashboard cursor is on.
---@field kind string "worktree", "env", "standalone" or "repo"
---@field env string|nil
---@field repo string|nil
---@field label string e.g. "alpha/winter"
---@field path string|nil directory of the checkout or environment

---@class winter.ActionContext
---@field cfg Winter.Config
---@field root string workspace root
---@field status table the status document on screen
---@field close fun() close the dashboard
---@field refresh fun()
---@field find fun(delta: integer) move to the next (1) or previous (-1) search match
---@field search fun() go to the search box
---@field advance fun(delta: integer) the next or previous match, or row without a search
---@field rows fun(direction: integer, distance: "one"|"half"|"all") move down (1) or up (-1)
---@field scroll_services fun(direction: integer)
---@field maximize fun() toggle the full size
---@field toggle_services fun() hide or show the services
---@field history fun(delta: integer) an older (-1) or newer (1) search
---@field help fun() toggle the list of keys

local M = {}

---@type table<string, string>
M.default_keys = {
  ["<cr>"] = "open",
  o = "open",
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
  ["<2-leftmouse>"] = "open",
  ["<tab>"] = "next",
  ["<c-tab>"] = "next",
  ["<s-tab>"] = "previous",
  ["<c-s-tab>"] = "previous",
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
  ["<c-n>"] = "next_match",
  ["<c-s-n>"] = "previous_match",
  ["<c-p>"] = "previous_match",
  n = "next_match",
  N = "previous_match",
}

local function warn(message)
  vim.notify("winter.nvim: " .. message, vim.log.levels.WARN)
end

---Change directory to the selection.
function M.open(sel, ctx)
  if not sel.path then
    return warn("no directory known for " .. sel.label)
  end
  -- Close first: the switch may restore a session, and belongs to the window behind.
  ctx.close()
  require("winter.session").switch_to(sel.path, sel.label, {
    use_sessions = ctx.cfg.use_sessions,
    create_sessions = ctx.cfg.create_sessions,
    session_dir = ctx.cfg.session_dir,
    cd_command = ctx.cfg.cd_command,
  })
  require("winter.workspace").pin(ctx.root)
end

---@param whole_env boolean diff every repo of the environment
---@param mode? string defaults to `config.diff.mode`
---@param base? string defaults to each repo's main branch
local function diff(whole_env, mode, base)
  return function(sel, ctx)
    mode = mode or ctx.cfg.diff.mode or "branch"
    if sel.env then
      require("winter.diff").open(ctx.cfg, {
        env = sel.env,
        repo = not whole_env and sel.repo or nil,
        mode = mode,
        base = base,
        status = ctx.status,
        root = ctx.root,
      })
    elseif whole_env then
      warn("not in an environment")
    elseif sel.path then
      require("winter.diff").open_checkout(ctx.cfg, sel.path, sel.label, mode, base or "@{upstream}")
    end
  end
end

M.diff = function(sel, ctx)
  diff(false)(sel, ctx)
end
M.diff_env = function(sel, ctx)
  diff(true)(sel, ctx)
end
M.diff_main = diff(false, "branch")
M.diff_env_main = diff(true, "branch")
M.diff_master = diff(false, "branch", "origin/master")
M.diff_env_master = diff(true, "branch", "origin/master")
M.diff_previous = diff(false, "branch", "HEAD~1")
M.diff_env_previous = diff(true, "branch", "HEAD~1")

---Open a snacks picker over the selection. An environment is searched through
--- its worktrees: the workspace repo ignores the environment directory itself.
---@param source string
local function search(source)
  return function(sel, ctx)
    if not sel.path then
      return warn("no directory known for " .. sel.label)
    end
    local opts = { cwd = sel.path, title = sel.label }
    if sel.kind == "env" then
      opts.dirs = {}
      for _, env in ipairs(ctx.status.environments or {}) do
        for _, wt in ipairs(env.name == sel.env and env.worktrees or {}) do
          opts.dirs[#opts.dirs + 1] = sel.path .. "/" .. wt.repo
        end
      end
    end
    ctx.close()
    require("snacks").picker[source](opts)
  end
end

M.files = search("files")
M.grep = search("grep")

function M.log(sel, ctx)
  if sel.kind == "env" or not sel.path then
    return warn("select a repo to see its log")
  end
  ctx.close()
  require("snacks").picker.git_log({ cwd = sel.path, title = sel.label })
end

function M.yank(sel)
  local path = sel.path
  if path then
    vim.fn.setreg(vim.v.register, path)
    vim.api.nvim_echo({ { "yanked ", "Comment" }, { path, "Directory" } }, false, {})
  end
end

function M.search(_, ctx)
  ctx.search()
end

---Start a search from nothing.
function M.new_search(_, ctx)
  ctx.search(true)
end

function M.next_match(_, ctx)
  ctx.find(1)
end

function M.previous_match(_, ctx)
  ctx.find(-1)
end

function M.row_down(_, ctx)
  ctx.rows(1, "one")
end

function M.row_up(_, ctx)
  ctx.rows(-1, "one")
end

function M.half_page_down(_, ctx)
  ctx.rows(1, "half")
end

function M.half_page_up(_, ctx)
  ctx.rows(-1, "half")
end

function M.first_row(_, ctx)
  ctx.rows(-1, "all")
end

---The last row, or with a count of 1 the first, as `1G` is in a file.
function M.last_row(_, ctx)
  ctx.rows(vim.v.count == 1 and -1 or 1, "all")
end

function M.services_down(_, ctx)
  ctx.scroll_services(1)
end

function M.services_up(_, ctx)
  ctx.scroll_services(-1)
end

function M.maximize(_, ctx)
  ctx.maximize()
end

function M.toggle_services(_, ctx)
  ctx.toggle_services()
end

function M.older_search(_, ctx)
  ctx.history(-1)
end

function M.newer_search(_, ctx)
  ctx.history(1)
end

function M.help(_, ctx)
  ctx.help()
end

---The next match of a search, or the next row when there is none.
function M.next(_, ctx)
  ctx.advance(1)
end

function M.previous(_, ctx)
  ctx.advance(-1)
end

function M.refresh(_, ctx)
  ctx.refresh()
end

---Leave for winter's own terminal dashboard.
---winter's own dashboard, which leads back here when it is quit.
function M.tui(_, ctx)
  ctx.close()
  require("winter.tui").open(ctx.cfg, {
    on_quit = function()
      require("winter.dashboard").open(ctx.cfg, ctx.opts or {})
    end,
  })
end

function M.close(_, ctx)
  ctx.close()
end

return M
