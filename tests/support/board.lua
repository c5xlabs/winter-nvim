-- Opening the dashboard on fake clients, and driving it with keys.

local fakes = require("support.fakes")
local fixtures = require("support.fixtures")

local M = {}

M.ROOT = "/fake/board"

---Feed keys as typed, and wait for them to be handled. Insert mode ends with each
--- call, as the `x` flag of `nvim_feedkeys` has it.
---@param keys string
function M.feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "mx", false)
end

---The file type of the current pane, after `keys`.
---@param keys string
---@return string
function M.pane_after(keys)
  M.feed(keys)
  return vim.bo.filetype
end

---The window of a dashboard pane.
---@param name "search"|"dashboard"|"services"
---@return integer
function M.win(name)
  return vim.fn.bufwinid(vim.fn.bufnr("winter://" .. name))
end

---The dashboard's collaborators, over fake clients. Calls of the capabilities that
--- leave the dashboard are recorded in `deps.calls` by name.
---@param opts? { config?: table, routes?: table[], status?: table, root?: string }
---@return winter.DashboardDeps|{ calls: table<string, table[]>, runner: table }
function M.deps(opts)
  opts = opts or {}
  local root = opts.root or M.ROOT
  local runner = fakes.runner(fakes.workspace_routes(root, opts.status or fixtures.board_status, opts.routes))
  local clients = fakes.clients(runner)
  local calls = {}
  local function record(name)
    return function(...)
      calls[name] = calls[name] or {}
      table.insert(calls[name], { ... })
    end
  end
  return {
    config = vim.tbl_deep_extend("force", require("winter.config").defaults, opts.config or {}),
    cli = clients.cli,
    git = clients.git,
    find_root = function()
      return root
    end,
    switch_to = record("switch_to"),
    diff = record("diff"),
    diff_checkout = record("diff_checkout"),
    pick = record("pick"),
    tui = record("tui"),
    calls = calls,
    runner = runner,
  }
end

---Open the dashboard on `fixtures.board_status`, run `fn`, and close it again.
---@param position "float"|"tab"
---@param fn fun(dashboard: table, deps: table, home: integer)
---@param opts? table as `M.deps`
function M.with(position, fn, opts)
  opts = vim.deepcopy(opts or {})
  opts.config = vim.tbl_deep_extend("force", { dashboard = { position = position } }, opts.config or {})
  local dashboard = require("winter.dashboard")
  local deps = M.deps(opts)
  local home = vim.api.nvim_get_current_tabpage()
  dashboard.open(deps)
  local ok, err = pcall(fn, dashboard, deps, home)
  dashboard.close()
  if not ok then
    error(err, 0)
  end
end

---Run `fn` with the editor at a size, and restore it.
---@param columns integer
---@param lines integer
---@param fn fun()
function M.sized(columns, lines, fn)
  local before = { vim.o.columns, vim.o.lines }
  vim.o.columns, vim.o.lines = columns, lines
  local ok, err = pcall(fn)
  vim.o.columns, vim.o.lines = before[1], before[2]
  if not ok then
    error(err, 0)
  end
end

---Replace `module[name]` while `fn` runs.
---@param module table
---@param name string
---@param value any
---@param fn fun()
function M.stubbed(module, name, value, fn)
  local before = module[name]
  module[name] = value
  local ok, err = pcall(fn)
  module[name] = before
  if not ok then
    error(err, 0)
  end
end

return M
