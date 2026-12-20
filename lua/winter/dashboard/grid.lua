---@mod winter.dashboard.grid The status grid, laid out
---@brief [[
--- Pure: from the status document and what is known besides, the lines of the grid,
--- its highlights and its selectable cells. Columns are padded by display width,
--- while cells and highlights are byte ranges: "·" is wider in bytes than on screen.
---
--- Two sections, each titled in the middle: the standalones with their latest
--- commits, a row each; then the feature repositories, a row per repo and a column
--- per environment. The legend is on the last line.
---@brief ]]

local cells = require("winter.status.cells")
local document = require("winter.status.document")

local M = {}

---@class winter.DashHighlight
---@field row integer
---@field col_start integer
---@field col_end integer
---@field hl_group string

---@class winter.DashGrid
---@field lines string[]
---@field cells winter.DashCell[]
---@field highlights winter.DashHighlight[]

---@class winter.DashExtra What the grid shows beyond the status document; any of it may still be loading.
---@field badges? table<string, { [1]: string, [2]: string }> service badge by environment
---@field commits? table<string, string> latest commit subject by standalone
---@field workspace? winter.Checkout the workspace repo itself
---@field width? integer columns to center the titles and the legend in
---@field height? integer lines to fill, so that the legend is on the last one

---@class winter.DashColumns Comfortable widths, as far as the window allows.
---@field repo integer the column of repo names
---@field other integer any other column

local PIN = "\u{1F4CC}\u{FE0E} "
local GAP = "  "

local LEGEND = {
  { "+N", "WinterDashAhead", "ahead of main" },
  { "-N", "WinterDashBehind", "behind main" },
  { "N files", "WinterDashDirty", "uncommitted" },
  { "[+N, -N]", "WinterDashDiverged", "ahead/behind tracking" },
  { "[+]", "WinterDashUnborn", "upstream not pushed yet" },
  { cells.CLEAN, "WinterDashClean", "clean" },
  { "-", nil, "not held" },
}

local width = vim.api.nvim_strwidth

---Widen columns toward comfortable widths, as far as there is room. Short of room,
--- every column gives up the same share.
---@param needed integer[] what the content needs
---@param comfortable integer[]
---@param available integer columns for all of them together
---@return integer[]
function M.relax(needed, comfortable, available)
  local need, want = 0, 0
  for index, w in ipairs(needed) do
    need = need + w
    want = want + math.max(0, comfortable[index] - w)
  end
  local share = want > 0 and math.max(0, math.min(1, (available - need) / want)) or 0
  local relaxed = {}
  for index, w in ipairs(needed) do
    relaxed[index] = w + math.floor(math.max(0, comfortable[index] - w) * share)
  end
  return relaxed
end

---A piece of a line: text, its highlight (a group or byte spans within it), and the
--- columns it takes at least.
---@alias winter.DashPiece { [1]: string, [2]?: string|table[], [3]?: integer }

---Lines in the making, with their highlights and cells.
---@class winter.DashWriter
local Writer = {}
Writer.__index = Writer

local function writer()
  return setmetatable({ lines = {}, cells = {}, highlights = {}, text = "", vcol = 0 }, Writer)
end

---Append to the current line.
---@param str string
---@param hl? string|table[]
---@param min_width? integer
---@param cell? winter.DashCell recorded as selectable, over this stretch
function Writer:put(str, hl, min_width, cell)
  local start, str_width = #self.text, width(str)
  for _, span in ipairs(type(hl) == "string" and { { 0, #str, hl } } or hl or {}) do
    if span[1] < span[2] then
      self.highlights[#self.highlights + 1] =
        { row = #self.lines, col_start = start + span[1], col_end = start + span[2], hl_group = span[3] }
    end
  end
  self.text = self.text .. str .. (" "):rep((min_width or 0) - str_width)
  if cell then
    cell.row, cell.col_start, cell.col_end, cell.vcol = #self.lines, start, #self.text, self.vcol
    self.cells[#self.cells + 1] = cell
  end
  self.vcol = self.vcol + math.max(str_width, min_width or 0)
end

---Put pieces next to each other, as one stretch.
---@param pieces winter.DashPiece[]
---@param min_width? integer
---@param cell? winter.DashCell
function Writer:pieces(pieces, min_width, cell)
  local str, spans = "", {}
  for _, piece in ipairs(pieces) do
    local start = #str
    for _, span in ipairs(type(piece[2]) == "string" and { { 0, #piece[1], piece[2] } } or piece[2] or {}) do
      spans[#spans + 1] = { start + span[1], start + span[2], span[3] }
    end
    str = str .. piece[1] .. (" "):rep((piece[3] or 0) - width(piece[1]))
  end
  self:put(str, spans, min_width, cell)
end

function Writer:finish()
  self.lines[#self.lines + 1] = self.text
  self.text, self.vcol = "", 0
end

---@param str string
---@param hl? string
function Writer:line(str, hl)
  self:put(str, hl)
  self:finish()
end

---A section title, in the middle, then a blank line.
---@param title string
---@param available integer
function Writer:heading(title, available)
  self:put((" "):rep(math.max(2, math.floor((available - width(title)) / 2))))
  self:line(title, "WinterDashSection")
  self:line("")
end

---Pieces' total width.
---@param pieces winter.DashPiece[]
---@return integer
local function pieces_width(pieces)
  local total = 0
  for _, piece in ipairs(pieces) do
    total = total + math.max(piece[3] or 0, width(piece[1]))
  end
  return total
end

---@param out winter.DashWriter
---@param status table
---@param extra winter.DashExtra
---@param columns winter.DashColumns
local function standalones(out, status, extra, columns)
  local available = extra.width or 0
  out:heading("Standalone Repositories", available)
  local rows = vim.list_extend({ extra.workspace }, status.standalones or {})
  if #rows == 0 then
    out:line("  (none)")
    return
  end
  local needed = { width("Repositories"), width("Branch"), width("Status") }
  for _, row in ipairs(rows) do
    needed[1] = math.max(needed[1], width(row.repo or "?"))
    needed[2] = math.max(needed[2], width(row.branch or "—"))
    needed[3] = math.max(needed[3], width(cells.checkout(row).text))
  end
  local commit_width = width("Latest Commit")
  for _, subject in pairs(extra.commits or {}) do
    commit_width = math.max(commit_width, width(subject))
  end
  for index, w in ipairs(needed) do
    needed[index] = w + #GAP
  end
  local widths = M.relax(needed, { columns.repo, columns.other, columns.other }, available - 4 - commit_width)
  out:put("  ")
  out:pieces({
    { "Repositories", "WinterDashHeader", widths[1] },
    { "Branch", "WinterDashHeader", widths[2] },
    { "Status", "WinterDashHeader", widths[3] },
    { "Latest Commit", "WinterDashHeader" },
  })
  out:finish()
  for _, row in ipairs(rows) do
    local state = cells.checkout(row)
    out:put("  ")
    out:pieces({
      { row.repo or "?", nil, widths[1] },
      { row.branch or "—", nil, widths[2] },
      { state.text, state.spans, widths[3] },
      { extra.commits and extra.commits[row.repo] or "", "WinterDashClean" },
    }, nil, { kind = "standalone", repo = row.repo or "?" })
    out:finish()
  end
end

---An environment's title: its badge, name and extensions.
---@param env table
---@param badge? { [1]: string, [2]: string }
---@return winter.DashPiece[]
local function env_title(env, badge)
  local pieces = {}
  if badge then
    pieces = { badge, { " " } }
  end
  pieces[#pieces + 1] = { env.name:sub(1, 1):upper() .. env.name:sub(2), "WinterDashHeader" }
  local extensions = type(env.extensions) == "table" and env.extensions or {}
  local keys = vim.tbl_keys(extensions)
  table.sort(keys)
  for _, key in ipairs(keys) do
    pieces[#pieces + 1] = { " " .. extensions[key], "WinterDashBadge" }
  end
  return pieces
end

---A repo's name, after its pin when any repo is pinned, then the state of its
--- source checkout unless that is clean.
---@param repo string
---@param index winter.RepoIndex
---@param source table|nil
---@return winter.DashPiece[]
local function repo_name(repo, index, source)
  local pieces = {}
  if next(index.pinned) then
    pieces[1] = { index.pinned[repo] and PIN or "", "WinterDashBadge", width(PIN) }
  end
  pieces[#pieces + 1] = { repo }
  local state = cells.checkout(source or {})
  if not cells.is_clean(state) then
    pieces[#pieces + 1] = { " " }
    pieces[#pieces + 1] = { state.text, state.spans }
  end
  return pieces
end

---@param out winter.DashWriter
---@param status table
---@param extra winter.DashExtra
---@param columns winter.DashColumns
local function feature_repositories(out, status, extra, columns)
  out:heading("Feature Repositories", extra.width or 0)
  local envs = status.environments or {}
  if #envs == 0 then
    out:line("  (no environments)")
    return
  end
  local index, sources = document.repos(status), document.sources(status)

  local names, repo_width = {}, 24
  for _, repo in ipairs(index.repos) do
    names[repo] = repo_name(repo, index, sources[repo])
    repo_width = math.max(repo_width, pieces_width(names[repo]))
  end
  local titles, widths = {}, {}
  for _, env in ipairs(envs) do
    titles[env.name] = env_title(env, extra.badges and extra.badges[env.name])
    local w = math.max(12, pieces_width(titles[env.name]), width(env.feature_branch or "—"))
    for _, worktree in ipairs(env.worktrees or {}) do
      w = math.max(w, width(cells.worktree(worktree).text))
    end
    widths[env.name] = w
  end

  -- Columns are counted with the gap after them.
  local needed, comfortable = { repo_width + #GAP }, { columns.repo }
  for _, env in ipairs(envs) do
    needed[#needed + 1] = widths[env.name] + #GAP
    comfortable[#comfortable + 1] = columns.other
  end
  local relaxed = M.relax(needed, comfortable, (extra.width or 0) - 2)
  repo_width = relaxed[1] - #GAP
  for position, env in ipairs(envs) do
    widths[env.name] = relaxed[position + 1] - #GAP
  end

  out:put("  ")
  out:put("Repositories", "WinterDashHeader", repo_width)
  for _, env in ipairs(envs) do
    out:put(GAP)
    out:pieces(titles[env.name], widths[env.name], { kind = "env", env = env.name })
  end
  out:finish()
  out:put("", nil, repo_width + 2)
  for _, env in ipairs(envs) do
    out:put(GAP)
    out:put(env.feature_branch or "—", "WinterDashHeader", widths[env.name])
  end
  out:finish()

  for _, repo in ipairs(index.repos) do
    out:put("  ")
    out:pieces(names[repo], repo_width, { kind = "repo", repo = repo })
    for _, env in ipairs(envs) do
      out:put(GAP)
      local worktree = index.by_env[env.name][repo]
      if worktree then
        local state = cells.trim(cells.worktree(worktree))
        out:put(state.text, state.spans, widths[env.name], { kind = "worktree", env = env.name, repo = repo })
      else
        out:put("-", nil, widths[env.name])
      end
    end
    out:finish()
  end
end

---@param out winter.DashWriter
---@param extra winter.DashExtra
local function legend(out, extra)
  local pieces = {}
  for position, entry in ipairs(LEGEND) do
    vim.list_extend(
      pieces,
      { { position > 1 and "  " or "" }, { entry[1], entry[2] }, { " " .. entry[3], "WinterDashClean" } }
    )
  end
  while #out.lines + 1 < (extra.height or 0) do
    out:line("")
  end
  out:put((" "):rep(math.max(2, math.floor(((extra.width or 0) - pieces_width(pieces)) / 2))))
  for _, piece in ipairs(pieces) do
    out:put(piece[1], piece[2])
  end
  out:finish()
end

---Lay out the grid.
---@param status table the status document
---@param extra? winter.DashExtra
---@param columns? winter.DashColumns defaults to 42 and 22, as in winter's own dashboard
---@return winter.DashGrid
function M.build(status, extra, columns)
  extra = extra or {}
  columns = columns or { repo = 42, other = 22 }
  local out = writer()
  standalones(out, status, extra, columns)
  out:line("")
  feature_repositories(out, status, extra, columns)
  out:line("")
  legend(out, extra)
  return { lines = out.lines, cells = out.cells, highlights = out.highlights }
end

return M
