---@mod winter.core.git Reading checkouts with git
---@brief [[
--- A client for the read-only git commands the views need. Optional locks are off,
--- so a background read never gets in the way of a git command being typed. Results
--- arrive on the main loop; a failed command delivers nil.
---@brief ]]

local process = require("winter.core.process")

local M = {}

---@class winter.Commit
---@field hash string
---@field age string
---@field subject string

---@class winter.Git
---@field runner winter.Runner
---@field schedule fun(fn: fun())
local Git = {}
Git.__index = Git

---@param opts? { runner?: winter.Runner, schedule?: fun(fn: fun()) }
---@return winter.Git
function M.new(opts)
  opts = opts or {}
  return setmetatable({ runner = opts.runner or process.system, schedule = opts.schedule or vim.schedule }, Git)
end

---Run git in a checkout.
---@param path string
---@param args string[]
---@param on_done fun(lines: string[]|nil)
function Git:lines(path, args, on_done)
  local argv = vim.list_extend({ "git", "--no-optional-locks", "-C", path }, args)
  process.collect(self.runner, argv, { schedule = self.schedule }, function(lines, code)
    on_done(code == 0 and lines or nil)
  end)
end

---`git status --porcelain=v2 --branch`: see `winter.status.document.checkout`.
---@param path string
---@param on_done fun(lines: string[]|nil)
function Git:porcelain(path, on_done)
  self:lines(path, { "status", "--porcelain=v2", "--branch" }, on_done)
end

---`git status --short --branch`: a branch line, then one per change.
---@param path string
---@param on_done fun(lines: string[]|nil)
function Git:short_status(path, on_done)
  self:lines(path, { "status", "--short", "--branch" }, on_done)
end

local LOG_FORMAT = "--format=%h%x09%cr%x09%s"

---Read lines of `LOG_FORMAT`.
---@param lines string[]
---@return winter.Commit[]
function M.parse_log(lines)
  local commits = {}
  for _, line in ipairs(lines) do
    local hash, age, subject = line:match("^([^\t]*)\t([^\t]*)\t(.*)$")
    if hash then
      commits[#commits + 1] = { hash = hash, age = age, subject = subject }
    end
  end
  return commits
end

---The latest commits.
---@param path string
---@param count integer
---@param on_done fun(commits: winter.Commit[]|nil)
function Git:log(path, count, on_done)
  self:lines(path, { "log", "-n", tostring(count), LOG_FORMAT }, function(lines)
    on_done(lines and M.parse_log(lines))
  end)
end

---The URL of the `origin` remote.
---@param path string
---@param on_done fun(url: string|nil)
function Git:remote_url(path, on_done)
  self:lines(path, { "config", "--get", "remote.origin.url" }, function(lines)
    on_done(lines and lines[1])
  end)
end

return M
