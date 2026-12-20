---@mod winter.status.cells How the state of a checkout is written
---@brief [[
--- One short piece of text per checkout, the same in the dashboard, the pickers and
--- their previews, and the same as in winter's own dashboard:
---
---   +N         commits ahead of main           WinterDashAhead
---   -N         commits behind main             WinterDashBehind
---   N files    uncommitted changes             WinterDashDirty
---   [+A, -B]   ahead/behind its tracked branch WinterDashDiverged
---   [+]        commits, and no upstream yet    WinterDashUnborn
---   ·          none of these                   WinterDashClean
---
--- The two bracketed markers only show for a worktree that tracks something other
--- than `origin/<main_branch>`: otherwise the counts already say the same.
---@brief ]]

local M = {}

---@class winter.StatusCell
---@field text string
---@field spans { [1]: integer, [2]: integer, [3]: string }[] byte ranges of `text` and their groups

M.CLEAN = "·"

---Assemble pieces of `{ text, group? }` into a cell.
---@param pieces { [1]: string, [2]?: string }[]
---@return winter.StatusCell
local function assemble(pieces)
  if #pieces == 0 then
    return { text = M.CLEAN, spans = { { 0, #M.CLEAN, "WinterDashClean" } } }
  end
  local text, spans = "", {}
  for _, piece in ipairs(pieces) do
    local start = #text
    text = text .. piece[1]
    if piece[2] then
      spans[#spans + 1] = { start, #text, piece[2] }
    end
  end
  return { text = text, spans = spans }
end

---The counts, space-separated.
---@param ahead integer
---@param behind integer
---@param dirty integer
---@return { [1]: string, [2]?: string }[]
local function counts(ahead, behind, dirty)
  local pieces = {}
  local function add(text, group)
    if #pieces > 0 then
      pieces[#pieces + 1] = { " " }
    end
    pieces[#pieces + 1] = { text, group }
  end
  if ahead > 0 then
    add("+" .. ahead, "WinterDashAhead")
  end
  if behind > 0 then
    add("-" .. behind, "WinterDashBehind")
  end
  if dirty > 0 then
    add(dirty == 1 and "1 file" or (dirty .. " files"), "WinterDashDirty")
  end
  return pieces
end

---Whether a worktree tracks something other than its main branch. An older CLI
--- leaves out `main_branch`; then the markers show, as they used to.
---@param worktree table
---@return boolean
local function tracks_elsewhere(worktree)
  if worktree.main_branch == nil or worktree.upstream == nil then
    return true
  end
  return worktree.upstream ~= ("origin/" .. tostring(worktree.main_branch))
end

---The cell of a worktree in an environment.
---@param worktree table as in the status document
---@return winter.StatusCell
function M.worktree(worktree)
  local ahead = worktree.ahead or 0
  local pieces = counts(ahead, worktree.behind or 0, worktree.dirty or 0)
  if tracks_elsewhere(worktree) then
    local tracking_ahead, tracking_behind = worktree.tracking_ahead or 0, worktree.tracking_behind or 0
    if tracking_ahead > 0 or tracking_behind > 0 then
      local parts = {}
      if tracking_ahead > 0 then
        parts[#parts + 1] = "+" .. tracking_ahead
      end
      if tracking_behind > 0 then
        parts[#parts + 1] = "-" .. tracking_behind
      end
      pieces[#pieces + 1] = { " [" .. table.concat(parts, ", ") .. "]", "WinterDashDiverged" }
    elseif worktree.tracking_ref_present == false and ahead > 0 then
      pieces[#pieces + 1] = { " [+]", "WinterDashUnborn" }
    end
  end
  return assemble(pieces)
end

---The cell of a checkout outside the environments: a source checkout or a standalone.
---@param checkout table|winter.Checkout
---@return winter.StatusCell
function M.checkout(checkout)
  return assemble(counts(checkout.ahead_origin or 0, checkout.behind_origin or 0, checkout.dirty or 0))
end

---Whether a cell says there is nothing to report.
---@param cell winter.StatusCell
---@return boolean
function M.is_clean(cell)
  return cell.text == M.CLEAN
end

-- What needs attention first, when a cell says several things.
local URGENCY = { "WinterDashDirty", "WinterDashDiverged", "WinterDashBehind", "WinterDashUnborn", "WinterDashAhead" }

---The most pressing group in a cell.
---@param cell winter.StatusCell|nil
---@return string|nil group nil when clean
function M.most_pressing(cell)
  for _, group in ipairs(URGENCY) do
    for _, span in ipairs(cell and cell.spans or {}) do
      if span[3] == group then
        return group
      end
    end
  end
  return nil
end

---Without the space that separates a lone tracking marker from counts.
---@param cell winter.StatusCell
---@return winter.StatusCell
function M.trim(cell)
  local lead = #cell.text:match("^ *")
  if lead == 0 then
    return cell
  end
  local spans = {}
  for index, span in ipairs(cell.spans) do
    spans[index] = { math.max(0, span[1] - lead), span[2] - lead, span[3] }
  end
  return { text = cell.text:sub(lead + 1), spans = spans }
end

---Every checkout's cell in a status document, by label: `env/repo` for worktrees,
--- the repo for standalones.
---@param status table
---@return table<string, winter.StatusCell>
function M.of_status(status)
  local result = {}
  for _, env in ipairs(status.environments or {}) do
    for _, worktree in ipairs(env.worktrees or {}) do
      result[env.name .. "/" .. worktree.repo] = M.worktree(worktree)
    end
  end
  for _, checkout in ipairs(status.standalones or {}) do
    result[checkout.repo] = M.checkout(checkout)
  end
  return result
end

return M
