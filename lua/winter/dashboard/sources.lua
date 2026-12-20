---@mod winter.dashboard.sources What the dashboard reads besides the status document
---@brief [[
--- The status document leaves out where the standalones live, their latest commits
--- and the workspace repo itself. These are read here, through the clients the
--- dashboard was given.
---@brief ]]

local document = require("winter.status.document")

local M = {}

---@class winter.DashSurroundings
---@field paths table<string, string> directory by label, the workspace repo's name included
---@field commits table<string, string> latest commit subject by standalone and workspace repo
---@field workspace winter.Checkout|nil the workspace repo

---Read the surroundings of a workspace. Calls back once, when everything is read.
---@param clients { cli: winter.Cli, git: winter.Git }
---@param root string
---@param status table the status document
---@param on_done fun(surroundings: winter.DashSurroundings)
function M.surroundings(clients, root, status, on_done)
  local name = vim.fs.basename(root)
  local found = { paths = { [name] = root }, commits = {}, workspace = nil }
  clients.cli:worktrees(root, function(items)
    for _, item in ipairs(items or {}) do
      found.paths[item.label] = item.path
    end
    local pending = 1
    local function done()
      pending = pending - 1
      if pending == 0 then
        on_done(found)
      end
    end
    for _, row in ipairs(vim.list_extend({ { repo = name } }, status.standalones or {})) do
      local path = found.paths[row.repo]
      if path then
        pending = pending + 1
        clients.git:log(path, 1, function(commits)
          found.commits[row.repo] = commits and commits[1] and commits[1].subject
          done()
        end)
      end
    end
    clients.git:porcelain(root, function(lines)
      found.workspace = lines and document.checkout(name, lines)
      done()
    end)
  end)
end

return M
