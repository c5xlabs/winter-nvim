---@mod winter.status.document The workspace status document
---@brief [[
--- `winter workspace status --json` describes every environment, worktree, source
--- checkout and standalone. This module decodes it and answers the questions that
--- several views ask of it, so that they agree.
---
--- Fields read: `environments[] { name, feature_branch, port_base, extensions,
--- worktrees[] { repo, ahead, behind, dirty, tracking_ahead, tracking_behind,
--- tracking_ref_present, upstream, main_branch, pinned } }`, `projects[] { repo,
--- ahead_origin, behind_origin, dirty }` and `standalones[] { repo, branch,
--- ahead_origin, behind_origin, dirty }`.
---@brief ]]

local M = {}

---@class winter.Checkout The state of a checkout outside the environments.
---@field repo string
---@field branch? string
---@field ahead_origin integer
---@field behind_origin integer
---@field dirty integer

---Decode the document. JSON null becomes nil: `vim.NIL` is truthy, and would
--- survive `x or default`.
---@param json string|nil
---@return table|nil status
---@return string|nil err
function M.parse(json)
  json = vim.trim(json or "")
  if json == "" then
    return nil, "winter CLI returned empty output"
  end
  local ok, decoded = pcall(vim.json.decode, json, { luanil = { object = true } })
  if not ok then
    return nil, ("failed to parse winter CLI JSON: %s"):format(tostring(decoded))
  end
  if type(decoded) ~= "table" then
    return nil, "winter CLI JSON is not an object"
  end
  return decoded, nil
end

---Read `git status --porcelain=v2 --branch` into the shape of a standalone: the
--- status document leaves out the workspace repo itself.
---@param repo string
---@param lines string[]
---@return winter.Checkout
function M.checkout(repo, lines)
  local checkout = { repo = repo, ahead_origin = 0, behind_origin = 0, dirty = 0 }
  for _, text in ipairs(lines) do
    local ahead, behind = text:match("^# branch%.ab %+(%d+) %-(%d+)")
    if ahead then
      checkout.ahead_origin, checkout.behind_origin = tonumber(ahead), tonumber(behind)
    elseif text:find("^# branch%.head ") then
      checkout.branch = text:match("^# branch%.head (.*)")
    elseif text:sub(1, 1) ~= "#" then
      checkout.dirty = checkout.dirty + 1
    end
  end
  return checkout
end

---@class winter.RepoIndex
---@field repos string[] every repo, in the order the environments first list them
---@field by_env table<string, table<string, table>> worktree by environment, then repo
---@field pinned table<string, boolean> repos pinned in some environment

---Index the worktrees of the environments by repo.
---@param status table
---@return winter.RepoIndex
function M.repos(status)
  local index, seen = { repos = {}, by_env = {}, pinned = {} }, {}
  for _, env in ipairs(status.environments or {}) do
    index.by_env[env.name] = {}
    for _, worktree in ipairs(env.worktrees or {}) do
      index.by_env[env.name][worktree.repo] = worktree
      index.pinned[worktree.repo] = worktree.pinned and true or index.pinned[worktree.repo]
      if not seen[worktree.repo] then
        seen[worktree.repo] = true
        index.repos[#index.repos + 1] = worktree.repo
      end
    end
  end
  return index
end

---The source checkouts of the projects, by repo.
---@param status table
---@return table<string, table>
function M.sources(status)
  local sources = {}
  for _, project in ipairs(status.projects or {}) do
    sources[project.repo] = project
  end
  return sources
end

---A worktree's label: where it lives, relative to the workspace root.
---@param env string
---@param repo string
---@return string
function M.worktree_label(env, repo)
  return env .. "/" .. repo
end

return M
