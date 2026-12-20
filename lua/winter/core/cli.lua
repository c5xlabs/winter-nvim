---@mod winter.core.cli The winter CLI
---@brief [[
--- A client for the commands this plugin runs. It owns their spelling, which
--- differs between the Rust CLI and a Python source tree selected with
--- `--winter=PATH`, and turns their output into values. Results arrive on the main
--- loop.
---
--- Argument order: the winter wrapper only honours `--winter=PATH` right after
--- the executable, so every argv is `{ cmd, <global args...>, <subcommand...> }`.
---
--- Contracts read: `workspace status --json` (see winter.status.document),
--- `workspace inspect worktrees --json` (`[{ kind, env, repo, name, label, path }]`)
--- and `workspace service status --json` (`{ envs: [{ env, port_base, services:
--- [{ name, state, health, ports }] }] }`).
---@brief ]]

local document = require("winter.status.document")
local process = require("winter.core.process")

local M = {}

-- Each command as the Rust CLI spells it, and as a Python source tree does.
local SPELLING = {
  status = { rust = { "workspace", "status", "--json" }, python = { "ws", "status", "--json" } },
  worktrees = { rust = { "workspace", "inspect", "worktrees", "--json" }, python = { "ws", "worktrees", "--json" } },
  services = { rust = { "workspace", "service", "status", "--json" }, python = { "service", "status", "--json" } },
  service = { rust = { "workspace", "service" }, python = { "service" } },
  dashboard = { rust = { "workspace", "dashboard" }, python = { "dashboard" } },
}

---@class winter.WorktreeItem
---@field kind string "worktree", "standalone" or "workspace"
---@field env string|nil
---@field repo string|nil
---@field name string|nil standalone name
---@field label string e.g. "alpha/winter"
---@field path string absolute path of the checkout

---@class winter.Cli
---@field cmd string
---@field args string[] global args
---@field runner winter.Runner
---@field schedule fun(fn: fun())
local Cli = {}
Cli.__index = Cli

---@class winter.CliOpts
---@field cmd string the executable
---@field args? string[] global args, such as `--winter=PATH`
---@field runner? winter.Runner defaults to `winter.core.process.system`
---@field schedule? fun(fn: fun()) how results reach the main loop; defaults to `vim.schedule`

---@param opts winter.CliOpts
---@return winter.Cli
function M.new(opts)
  return setmetatable({
    cmd = opts.cmd,
    args = opts.args or {},
    runner = opts.runner or process.system,
    schedule = opts.schedule or vim.schedule,
  }, Cli)
end

---Whether the global args select a Python source tree.
---@param args string[]
---@return boolean
function M.runs_python(args)
  for _, arg in ipairs(args or {}) do
    if vim.startswith(arg, "--winter=") then
      return true
    end
  end
  return false
end

---The same client with more global args.
---@param extra string[]
---@return winter.Cli
function Cli:with_args(extra)
  return M.new({
    cmd = self.cmd,
    args = vim.list_extend(vim.deepcopy(self.args), extra),
    runner = self.runner,
    schedule = self.schedule,
  })
end

---The argv of a command.
---@param command string a key of the spelling table
---@param ... string more arguments
---@return string[]
function Cli:argv(command, ...)
  local spelling = SPELLING[command][M.runs_python(self.args) and "python" or "rust"]
  local argv = vim.list_extend({ self.cmd }, self.args)
  vim.list_extend(argv, spelling)
  return vim.list_extend(argv, { ... })
end

---Run a command in `root` and deliver the result on the main loop.
---@param argv string[]
---@param root string
---@param on_exit fun(result: winter.ProcessResult)
function Cli:run(argv, root, on_exit)
  self.runner(argv, { cwd = root }, function(result)
    self.schedule(function()
      on_exit(result)
    end)
  end)
end

---The status document. `status` exits 1 when a checkout is dirty, ahead or behind,
--- with a full document all the same: output means success.
---@param root string
---@param on_done fun(status: table|nil, err: string|nil)
function Cli:status(root, on_done)
  self:run(self:argv("status"), root, function(result)
    if vim.trim(result.stdout) == "" then
      return on_done(nil, process.reason(result, "winter"))
    end
    on_done(document.parse(result.stdout))
  end)
end

---Decode the worktrees list, skipping entries without a label and a path.
---@param json string
---@return winter.WorktreeItem[]|nil items
---@return string|nil err
function M.parse_worktrees(json)
  json = vim.trim(json or "")
  if json == "" then
    return nil, "winter CLI returned empty output"
  end
  local ok, decoded = pcall(vim.json.decode, json, { luanil = { object = true } })
  if not ok or type(decoded) ~= "table" then
    return nil, "winter CLI did not return a list of worktrees"
  end
  local items = {}
  for _, entry in ipairs(decoded) do
    if type(entry) == "table" and type(entry.label) == "string" and type(entry.path) == "string" then
      items[#items + 1] = {
        kind = entry.kind or "worktree",
        env = entry.env,
        repo = entry.repo,
        name = entry.name,
        label = entry.label,
        path = entry.path,
      }
    end
  end
  return items, nil
end

---Every worktree, source checkout and standalone, with its directory.
---@param root string
---@param on_done fun(items: winter.WorktreeItem[]|nil, err: string|nil)
function Cli:worktrees(root, on_done)
  self:run(self:argv("worktrees"), root, function(result)
    if result.code ~= 0 then
      return on_done(nil, process.reason(result, "winter"))
    end
    on_done(M.parse_worktrees(result.stdout))
  end)
end

---@class winter.ServiceScope
---@field env string environment name, or "workspace"
---@field port_base integer|nil
---@field services { name: string, state: string, health?: string, ports?: integer[] }[]

---Decode the services document.
---@param json string
---@return winter.ServiceScope[]|nil
function M.parse_services(json)
  local ok, decoded = pcall(vim.json.decode, json or "", { luanil = { object = true } })
  if not ok or type(decoded) ~= "table" or type(decoded.envs) ~= "table" then
    return nil
  end
  return decoded.envs
end

---The state of every declared service. `raw` is the document as read, to tell
--- whether anything changed since last time.
---@param root string
---@param on_done fun(scopes: winter.ServiceScope[]|nil, err: string|nil, raw: string|nil)
function Cli:services(root, on_done)
  self:run(self:argv("services"), root, function(result)
    local scopes = M.parse_services(result.stdout)
    if not scopes then
      return on_done(nil, process.reason(result, "winter"))
    end
    on_done(scopes, nil, result.stdout)
  end)
end

---Start, stop or restart the services a pattern matches.
---@param root string
---@param verb "up"|"down"|"restart"
---@param pattern string `<scope>` or `<scope>/<service>`
---@param on_done fun(err: string|nil)
function Cli:service(root, verb, pattern, on_done)
  self:run(self:argv("service", verb, pattern), root, function(result)
    on_done(result.code ~= 0 and process.reason(result, "winter") or nil)
  end)
end

return M
