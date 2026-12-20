---@mod winter.dashboard Persistent toggle-able workspace status dashboard
---@brief [[
--- Opens three panes: a search box, the status grid, and the states of the
--- services. They float together over the editor, or fill a tab of their own with
--- `dashboard.position = "tab"`. The grid lives in a persistent `nofile` buffer named
--- `winter://dashboard`, hidden when not visible and reused across toggles.
--- `vim.uv` timers refresh everything in the background.
---
--- Entry point: `M.open(cfg, opts?, runner?)` — toggle open/close.
--- Public refresh: `M.refresh(cfg, opts?, runner?)` — re-fetch on demand.
--- Pure helper: `M.parse_status(json_string)` — decode/normalise status JSON.
--- Pure helper: `M.build_grid(status)` — render lines, cells, highlights.
---
---   :WinterDashboard     toggle the dashboard
---   :WinterRefresh       refresh the dashboard (no-op if not open)
---   :Winter dashboard    same as :WinterDashboard (via the :Winter umbrella)
---   :Winter refresh      same as :WinterRefresh   (via the :Winter umbrella)
---
--- User autocmd events fired by this module:
---
---   WinterDashboardOpened
---     Fired when the dashboard is opened.
---     data = { buf }   — `buf` is the dashboard buffer number.
---
---   WinterDashboardRefreshed
---     Fired after each async refresh has finished rendering new content.
---     data = { buf }   — `buf` is the dashboard buffer number.
---
---   WinterDashboardSelectionChanged
---     Fired when the cursor moves to a new cell.
---     Only fires when the selection actually changes (not on every redraw).
---     data = { buf, selection }   — see `winter.Selection` in winter.actions.
---
--- Example: bind buffer-local keys without the plugin imposing any.
---   vim.api.nvim_create_autocmd("User", {
---     pattern = "WinterDashboard*",
---     callback = function(ev)
---       local data = ev.data
---       -- data.buf is always set; data.selection only for SelectionChanged.
---     end,
---   })
---@brief ]]

local cli = require("winter.cli")
local workspace = require("winter.workspace")

local M = {}

-- ---------------------------------------------------------------------------
-- Module-level persistent state
-- ---------------------------------------------------------------------------

-- The buffer number is kept at MODULE level (not buffer-local) so toggle
-- calls can always find and reuse the same buffer across hide/show.
local _bufnr = nil

-- vim.uv timers that run while the dashboard is visible.
local _timers = {}

-- Guard against overlapping in-flight fetches: when a fetch is already in
-- flight we skip the next timer tick rather than stacking another request.
local _fetch_in_flight = false

-- Module-level cfg + opts snapshot used by the timer callback (set on open).
local _cfg = nil
local _opts = nil
local _runner = nil

-- Last successfully parsed status table, stored so dashboard quick-diff can
-- reuse it without a redundant CLI round-trip.
local _last_status = nil

-- Refresh intervals in milliseconds, the same as winter's own dashboard.
local REFRESH_INTERVAL_MS = 30000
local SERVICES_INTERVAL_MS = 5000

local SERVICES_WIDTH = 50

-- Stable buffer name used to identify the dashboard across sessions.
local BUF_NAME = "winter://dashboard"

-- Separate namespaces, so that redrawing one kind of mark leaves the others.
local NS = vim.api.nvim_create_namespace("winter_dashboard")
local NS_SELECTION = vim.api.nvim_create_namespace("winter_dashboard_sel")
local NS_MATCH = vim.api.nvim_create_namespace("winter_dashboard_match")
local NS_PROMPT = vim.api.nvim_create_namespace("winter_dashboard_prompt")

-- Cells of the last render.
---@type Winter.DashCell[]
local _cells = {}

-- The cell the cursor is on. The cursor is the source of truth; this is the last
-- cell it touched, kept so a re-render can find the same thing again.
---@type Winter.DashCell|nil
local _selected = nil

-- Workspace root on screen, and the directories of its standalone checkouts.
local _root = nil
local _paths = {}

-- What the status document leaves out.
---@type Winter.DashExtra
local _extra = {}

-- Service states, the document they came from, or why there are none.
---@type winter.ServiceScope[]|nil
local _services = nil
local _services_json = nil
local _services_err = nil
local _services_in_flight = false

-- The search box's text, and the cells it matches, best first.
local _query = ""
-- The match a search jumps to: the best one, which need not be the first on screen.
local _best ---@type Winter.DashCell|nil
local _jump_pending = false

-- Earlier searches, oldest first, for as long as Neovim runs.
local _history = {} ---@type string[]

-- The selected line among the services, and what each selectable line is. Until one is
-- picked there, the selection follows the environment selected in the grid.
local _service ---@type { env: string, service?: string }|nil
local _service_items = {} ---@type { line: integer, env: string, service?: string }[]
---@type Winter.DashCell[]
local _matches = {}

-- The dashboard's tab and windows while it is open.
---@type { float: boolean, beside: boolean, tab: integer, previous_tab: integer, previous_win: integer, backdrop: integer|nil, grid: integer, prompt: integer, prompt_buf: integer, services: integer, services_buf: integer }|nil
local _view = nil

---Re-read service states; defined with the other fetches.
local refresh_services
local global_args

-- Autocmds that live as long as the dashboard is open.
local GROUP = vim.api.nvim_create_augroup("winter_dashboard", { clear = true })

-- ---------------------------------------------------------------------------
-- Highlight groups
-- ---------------------------------------------------------------------------

---Set up winter dashboard highlight groups (idempotent via `default = true`).
--- Called once before the first render; subsequent calls are no-ops because
--- `default = true` only applies the link when no existing highlight is set.
function M.setup_highlights()
  -- Link status colors to Diagnostic* rather than Diff*/…Msg groups: themes
  -- commonly give those a background, which shows as a block behind the text.
  -- Green — commits ahead of upstream
  vim.api.nvim_set_hl(0, "WinterDashAhead", { link = "DiagnosticOk", default = true })
  -- Yellow — commits behind upstream
  vim.api.nvim_set_hl(0, "WinterDashBehind", { link = "DiagnosticWarn", default = true })
  -- Red — dirty (uncommitted changes)
  vim.api.nvim_set_hl(0, "WinterDashDirty", { link = "DiagnosticError", default = true })
  -- Cyan — tracking branch diverged from remote feature branch
  vim.api.nvim_set_hl(0, "WinterDashDiverged", { link = "DiagnosticInfo", default = true })
  -- Cyan — extension badges
  vim.api.nvim_set_hl(0, "WinterDashBadge", { link = "Special", default = true })
  -- Dim — clean repos, placeholder dots
  vim.api.nvim_set_hl(0, "WinterDashClean", { link = "Comment", default = true })

  -- The rest is the palette of winter's own dashboard. Its pale blues need a dark
  -- background, so a light one gets the dark blue throughout.
  local light = vim.o.background == "light"
  local function blue(name, dark, bold)
    vim.api.nvim_set_hl(0, name, { fg = light and "#1258c4" or dark, bold = bold, default = true })
  end
  blue("WinterDashSection", "#9bd7fa", true)
  blue("WinterDashHeader", "#cdebfc", true)
  -- Orange — unborn upstream (no remote tracking ref yet, but local commits)
  vim.api.nvim_set_hl(0, "WinterDashUnborn", { fg = "#ff8700", default = true })
  vim.api.nvim_set_hl(0, "WinterDashSelection", { bg = light and "#9bd7fa" or "#1258c4", default = true })
  -- The search line and its count follow the pickers.
  vim.api.nvim_set_hl(0, "WinterDashPrompt", { link = "SnacksPickerPrompt", default = true })
  vim.api.nvim_set_hl(0, "WinterDashTotals", { link = "SnacksPickerTotals", default = true })
  -- The pane that has the keyboard: its border and title. Its background is the theme's
  -- own, and the panes without the keyboard are a shade darker.
  vim.api.nvim_set_hl(0, "WinterDashFocus", { fg = light and "#0b6fae" or "#38b0f5", bold = true, default = true })
  local normal = vim.api.nvim_get_hl(0, { name = "NormalFloat", link = false })
  local inactive = { link = "NormalFloat", default = true }
  if normal.bg then
    local channels = {}
    for index, shift in ipairs({ 16, 8, 0 }) do
      channels[index] = math.floor(bit.band(bit.rshift(normal.bg, shift), 0xff) * (light and 0.92 or 0.66) + 0.5)
    end
    inactive = { fg = normal.fg, bg = ("#%02x%02x%02x"):format(unpack(channels)), default = true }
  end
  vim.api.nvim_set_hl(0, "WinterDashInactive", inactive)
  vim.api.nvim_set_hl(0, "WinterDashCursor", { blend = 100, nocombine = true, default = true })
  vim.api.nvim_set_hl(0, "WinterDashRow", { bg = light and "#d5deea" or "#34405c", default = true })
  vim.api.nvim_set_hl(0, "WinterDashSelectionInactive", { bg = light and "#cdebfc" or "#23406b", default = true })
  vim.api.nvim_set_hl(0, "WinterDashBackdrop", { bg = "#000000", default = true })
  vim.api.nvim_set_hl(0, "WinterDashMatch", { bg = light and "#e4f4fd" or "#1d3557", default = true })
end

---Return the current cell-coordinate table produced by the last render.
---@return Winter.DashCell[]
function M.get_cells()
  return _cells
end

---Return whether the refresh timer is currently active (non-nil and running).
--- Exposed for headless test probes; not part of the public API.
---@return boolean
function M._timer_active()
  return #_timers > 0
end

---Return whether the dashboard is open and watching its windows.
--- Exposed for headless test probes; not part of the public API.
---@return boolean
function M._winclosed_guard_active()
  return _view ~= nil
end

-- ---------------------------------------------------------------------------
-- Cells under the cursor — pure
-- ---------------------------------------------------------------------------

---The cell at a cursor position: the one under it, else the closest to the left
--- on that line, else the first on that line.
---@param cells Winter.DashCell[]
---@param row integer 0-based line
---@param col integer 0-based byte column
---@return Winter.DashCell|nil
function M.cell_at(cells, row, col)
  local first, best
  for _, cell in ipairs(cells) do
    if cell.row == row then
      if not first or cell.col_start < first.col_start then
        first = cell
      end
      if cell.col_start <= col and (not best or cell.col_start > best.col_start) then
        best = cell
      end
    end
  end
  return best or first
end

---The cell one step away; nil at the edge.
---@param cells Winter.DashCell[]
---@param from Winter.DashCell
---@param dir "h"|"j"|"k"|"l"
---@return Winter.DashCell|nil
function M.step(cells, from, dir)
  local best, best_score
  local sign = (dir == "l" or dir == "j") and 1 or -1
  local sideways = dir == "h" or dir == "l"
  local from_col = from.vcol or from.col_start
  for _, cell in ipairs(cells) do
    local rows = (cell.row - from.row) * sign
    local cols = (cell.vcol or cell.col_start) - from_col
    local score
    if sideways and rows == 0 and cols * sign > 0 then
      score = cols * sign
    elseif not sideways and rows > 0 then
      -- The nearest line wins; on it, the nearest column.
      score = rows * 100000 + math.abs(cols)
    end
    if score and (not best_score or score < best_score) then
      best, best_score = cell, score
    end
  end
  return best
end

-- ---------------------------------------------------------------------------
-- Pure helpers (unit-testable, no UI)
-- ---------------------------------------------------------------------------

---Decode and normalise `winter workspace status --json` output.
---
--- Returns the decoded top-level table on success, or nil + an error string
--- on empty / unparseable input.
---
---@param json_string string raw CLI stdout
---@return table|nil status, string|nil err
function M.parse_status(json_string)
  json_string = vim.trim(json_string or "")
  if json_string == "" then
    return nil, "winter CLI returned empty output"
  end

  -- Decode JSON null to nil: the default, vim.NIL, is truthy, so `x or default`
  -- would keep it.
  local ok, decoded = pcall(vim.json.decode, json_string, { luanil = { object = true } })
  if not ok then
    return nil, ("failed to parse winter CLI JSON: %s"):format(tostring(decoded))
  end

  if type(decoded) ~= "table" then
    return nil, "winter CLI JSON is not an object"
  end

  return decoded, nil
end

-- ---------------------------------------------------------------------------
-- Grid renderer — pure (no vim.api calls except in the caller)
-- ---------------------------------------------------------------------------

---@class Winter.DashCell
---@field row integer   0-based buffer line
---@field col_start integer byte offset (0-based)
---@field col_end integer   byte offset (exclusive)
---@field kind string   "env"|"repo"|"worktree"|"standalone"
---@field vcol? integer display column (0-based)
---@field env string|nil
---@field repo string|nil

---@class Winter.DashHl
---@field row integer    0-based buffer line
---@field col_start integer byte offset
---@field col_end integer   byte offset (exclusive)
---@field hl_group string

---@class Winter.DashGrid
---@field lines string[]
---@field cells Winter.DashCell[]
---@field highlights Winter.DashHl[]

-- Render a single worktree cell status string and collect highlight spans.
-- Returns: text, list of {col_offset, len, hl_group} relative to the start
-- of the cell text.
--
-- Rules (mirror the dashboard of the winter CLI, in order):
--   ahead > 0               → "+N"         [WinterDashAhead  / green]
--   behind > 0              → "-N"         [WinterDashBehind / yellow]
--   dirty == 1              → "1 file"     [WinterDashDirty  / red]
--   dirty > 1               → "N files"    [WinterDashDirty  / red]
--   tracking divergence     → " [+A, -B]"  [WinterDashDiverged / cyan]
--     (only nonzero components shown; only when ta>0 or tb>0,
--      AND tracking_differs_from_main)
--   unborn upstream         → " [+]"       [WinterDashUnborn / orange]
--     (when tracking_ref_present==false and ahead>0, and no divergence marker,
--      AND tracking_differs_from_main)
--   nothing applies (clean) → "·"          [WinterDashClean  / dim]
--
-- `tracking_differs_from_main`: the cyan/orange markers are only meaningful
-- when the upstream ref differs from origin/<main_branch> — otherwise the
-- ahead/behind counts above already describe the same fact. When main_branch
-- is absent (older CLI), we fall back to showing the markers (safe degradation).
local function render_worktree_cell(wt)
  local ahead = wt.ahead or 0
  local behind = wt.behind or 0
  local dirty = wt.dirty or 0
  local ta = wt.tracking_ahead or 0
  local tb = wt.tracking_behind or 0
  local trp = wt.tracking_ref_present
  if trp == nil then
    trp = true
  end

  -- Gate cyan/orange on tracking_differs_from_main (mirrors TUI logic).
  -- When main_branch is absent (older CLI), treat as differs=true so the
  -- markers still show (safe degradation to old behaviour).
  local tracking_differs_from_main
  if wt.main_branch ~= nil and wt.upstream ~= nil then
    tracking_differs_from_main = wt.upstream ~= ("origin/" .. tostring(wt.main_branch))
  else
    tracking_differs_from_main = true
  end

  local parts = {} -- { text, hl_group }
  local nothing = true

  if ahead > 0 then
    parts[#parts + 1] = { ("+" .. ahead), "WinterDashAhead" }
    nothing = false
  end
  if behind > 0 then
    if #parts > 0 then
      parts[#parts + 1] = { " ", nil }
    end
    parts[#parts + 1] = { ("-" .. behind), "WinterDashBehind" }
    nothing = false
  end
  if dirty == 1 then
    if #parts > 0 then
      parts[#parts + 1] = { " ", nil }
    end
    parts[#parts + 1] = { "1 file", "WinterDashDirty" }
    nothing = false
  elseif dirty > 1 then
    if #parts > 0 then
      parts[#parts + 1] = { " ", nil }
    end
    parts[#parts + 1] = { (dirty .. " files"), "WinterDashDirty" }
    nothing = false
  end

  -- Tracking divergence: append [+A,-B] (only nonzero components).
  -- Only shown when the upstream differs from origin/<main_branch>.
  if tracking_differs_from_main and (ta > 0 or tb > 0) then
    local div_parts = {}
    if ta > 0 then
      div_parts[#div_parts + 1] = ("+" .. ta)
    end
    if tb > 0 then
      div_parts[#div_parts + 1] = ("-" .. tb)
    end
    local div_text = " [" .. table.concat(div_parts, ", ") .. "]"
    parts[#parts + 1] = { div_text, "WinterDashDiverged" }
    nothing = false
  elseif tracking_differs_from_main and not trp and ahead > 0 then
    -- Unborn upstream: no remote tracking ref but local commits exist.
    parts[#parts + 1] = { " [+]", "WinterDashUnborn" }
    nothing = false
  end

  if nothing then
    local dot = "·"
    return dot, { { 0, #dot, "WinterDashClean" } }
  end

  -- Assemble text and compute byte offsets for highlights.
  local text = ""
  local spans = {} -- { col_start, col_end, hl_group }
  for _, part in ipairs(parts) do
    local start = #text -- byte offset before this part
    text = text .. part[1]
    local finish = #text
    if part[2] then
      spans[#spans + 1] = { start, finish, part[2] }
    end
  end

  return text, spans
end

-- Render a checkout status cell (source checkout or standalone) and collect spans.
local function render_checkout_cell(sc)
  local behind = sc.behind_origin or 0
  local ahead = sc.ahead_origin or 0
  local dirty = sc.dirty or 0

  local parts = {}
  local nothing = true

  if ahead > 0 then
    parts[#parts + 1] = { ("+" .. ahead), "WinterDashAhead" }
    nothing = false
  end
  if behind > 0 then
    if #parts > 0 then
      parts[#parts + 1] = { " ", nil }
    end
    parts[#parts + 1] = { ("-" .. behind), "WinterDashBehind" }
    nothing = false
  end
  if dirty == 1 then
    if #parts > 0 then
      parts[#parts + 1] = { " ", nil }
    end
    parts[#parts + 1] = { "1 file", "WinterDashDirty" }
    nothing = false
  elseif dirty > 1 then
    if #parts > 0 then
      parts[#parts + 1] = { " ", nil }
    end
    parts[#parts + 1] = { (dirty .. " files"), "WinterDashDirty" }
    nothing = false
  end

  if nothing then
    local dot = "·"
    return dot, { { 0, #dot, "WinterDashClean" } }
  end

  local text = ""
  local spans = {}
  for _, part in ipairs(parts) do
    local start = #text
    text = text .. part[1]
    local finish = #text
    if part[2] then
      spans[#spans + 1] = { start, finish, part[2] }
    end
  end

  return text, spans
end

-- The worktrees picker renders the same cells, so both views always agree.
M.render_worktree_cell = render_worktree_cell
M.render_checkout_cell = render_checkout_cell

---Where a cell lives, as the label the pickers use.
---@param cell Winter.DashCell
---@return string
local function label_of(cell)
  local kind = cell.kind
  if kind == "env" then
    return cell.env
  elseif kind == "worktree" then
    return cell.env .. "/" .. cell.repo
  elseif kind == "standalone" then
    return cell.repo
  end
  return "projects/" .. cell.repo
end

---Widen columns toward comfortable widths, as far as there is room. Short of room,
--- every column gives up the same share.
---@param widths integer[] what the content needs
---@param comfortable integer[]
---@param available integer columns for all of them together
---@return integer[]
function M.relax(widths, comfortable, available)
  local need, want = 0, 0
  for index, width in ipairs(widths) do
    need = need + width
    want = want + math.max(0, comfortable[index] - width)
  end
  local share = want > 0 and math.max(0, math.min(1, (available - need) / want)) or 0
  local relaxed = {}
  for index, width in ipairs(widths) do
    relaxed[index] = width + math.floor(math.max(0, comfortable[index] - width) * share)
  end
  return relaxed
end

-- Comfortable widths of a repo column and of any other, as in winter's own dashboard.
local REPO_WIDTH, COLUMN_WIDTH = 42, 22

---@class Winter.DashExtra What the grid shows beyond the status document; each part may still be loading.
---@field badges? table<string, { [1]: string, [2]: string }> service badge by environment
---@field commits? table<string, string> latest commit subject by standalone
---@field width? integer columns to center the section titles and the legend in
---@field height? integer lines to fill, so that the legend is on the last one
---@field workspace? table the workspace repo itself, in the shape of a standalone

local PIN = "\u{1F4CC}\u{FE0E} "

local LEGEND = {
  { "+N", "WinterDashAhead", "ahead of main" },
  { "-N", "WinterDashBehind", "behind main" },
  { "N files", "WinterDashDirty", "uncommitted" },
  { "[+N, -N]", "WinterDashDiverged", "ahead/behind tracking" },
  { "[+]", "WinterDashUnborn", "upstream not pushed yet" },
  { "·", "WinterDashClean", "clean" },
  { "-", nil, "not held" },
}

---Build display lines, cell-coordinate table, and highlight spans from a
--- decoded status table.
---
--- Columns are padded by display width, while cells and highlights are byte
--- ranges: markers such as "·" take more bytes than columns.
---
---@param status table decoded status document
---@param extra? Winter.DashExtra
---@return Winter.DashGrid
function M.build_grid(status, extra)
  extra = extra or {}
  local lines = {} ---@type string[]
  local cells = {} ---@type Winter.DashCell[]
  local highlights = {} ---@type Winter.DashHl[]
  local text, width = "", 0

  ---Append to the current line.
  ---@param str string
  ---@param hl? string|table[] a group for all of `str`, or spans within it
  ---@param min_width? integer pad to this many columns
  ---@param cell? Winter.DashCell record this stretch as a selectable cell
  local function put(str, hl, min_width, cell)
    local start, str_width = #text, vim.api.nvim_strwidth(str)
    local spans = type(hl) == "string" and { { 0, #str, hl } } or hl or {}
    for _, span in ipairs(spans) do
      if span[1] < span[2] then
        highlights[#highlights + 1] =
          { row = #lines, col_start = start + span[1], col_end = start + span[2], hl_group = span[3] }
      end
    end
    text = text .. str .. (" "):rep((min_width or 0) - str_width)
    if cell then
      cell.row, cell.col_start, cell.col_end, cell.vcol = #lines, start, #text, width
      cells[#cells + 1] = cell
    end
    width = width + math.max(str_width, min_width or 0)
  end
  local function finish()
    lines[#lines + 1] = text
    text, width = "", 0
  end
  local function line(str, hl)
    put(str, hl)
    finish()
  end
  ---Put pieces next to each other as one cell.
  ---@param pieces { [1]: string, [2]?: string|table[], [3]?: integer }[] text, highlight, width
  ---@param min_width? integer
  ---@param cell? Winter.DashCell
  local function put_pieces(pieces, min_width, cell)
    local str, spans = "", {}
    for _, piece in ipairs(pieces) do
      local start = #str
      for _, span in ipairs(type(piece[2]) == "string" and { { 0, #piece[1], piece[2] } } or piece[2] or {}) do
        spans[#spans + 1] = { start + span[1], start + span[2], span[3] }
      end
      str = str .. piece[1] .. (" "):rep((piece[3] or 0) - vim.api.nvim_strwidth(piece[1]))
    end
    put(str, spans, min_width, cell)
  end

  ---A section title, in the middle of the window.
  local function heading(title)
    local indent = math.floor(((extra.width or 0) - vim.api.nvim_strwidth(title)) / 2)
    put((" "):rep(math.max(2, indent)))
    line(title, "WinterDashSection")
    line("")
  end

  local strwidth = vim.api.nvim_strwidth
  local SEP = "  "

  -- Standalone repositories: one row each, with the latest commit.
  heading("Standalone Repositories")
  local rows = vim.list_extend({ extra.workspace }, status.standalones or {})
  if #rows == 0 then
    line("  (none)")
  else
    local widths = { strwidth("Repositories"), strwidth("Branch"), strwidth("Status") }
    for _, row in ipairs(rows) do
      widths[1] = math.max(widths[1], strwidth(row.repo or "?"))
      widths[2] = math.max(widths[2], strwidth(row.branch or "—"))
      widths[3] = math.max(widths[3], strwidth((render_checkout_cell(row))))
    end
    local commit_width = strwidth("Latest Commit")
    for _, subject in pairs(extra.commits or {}) do
      commit_width = math.max(commit_width, strwidth(subject))
    end
    for index, w in ipairs(widths) do
      widths[index] = w + #SEP
    end
    local comfortable = { REPO_WIDTH, COLUMN_WIDTH, COLUMN_WIDTH }
    widths = M.relax(widths, comfortable, (extra.width or 0) - 4 - commit_width)
    put("  ")
    put_pieces({
      { "Repositories", "WinterDashHeader", widths[1] },
      { "Branch", "WinterDashHeader", widths[2] },
      { "Status", "WinterDashHeader", widths[3] },
      { "Latest Commit", "WinterDashHeader" },
    })
    finish()
    for _, row in ipairs(rows) do
      local state, spans = render_checkout_cell(row)
      local cell = { kind = "standalone", repo = row.repo or "?" }
      put("  ")
      put_pieces({
        { row.repo or "?", nil, widths[1] },
        { row.branch or "—", nil, widths[2] },
        { state, spans, widths[3] },
        { extra.commits and extra.commits[row.repo] or "", "WinterDashClean" },
      }, nil, cell)
      finish()
    end
  end
  line("")

  -- Feature repositories: a row per repo, a column per environment.
  heading("Feature Repositories")
  local envs = status.environments or {}
  if #envs == 0 then
    line("  (no environments)")
  else
    local sources = {}
    for _, project in ipairs(status.projects or {}) do
      sources[project.repo] = project
    end
    local repos, seen, pinned, by_env = {}, {}, {}, {}
    for _, env in ipairs(envs) do
      by_env[env.name] = {}
      for _, wt in ipairs(env.worktrees or {}) do
        by_env[env.name][wt.repo] = wt
        pinned[wt.repo] = wt.pinned and true or pinned[wt.repo]
        if not seen[wt.repo] then
          seen[wt.repo] = true
          repos[#repos + 1] = wt.repo
        end
      end
    end

    -- A repo's name, then the state of its source checkout unless that is clean.
    local names, repo_width = {}, 24
    for _, repo in ipairs(repos) do
      local pieces = {}
      if next(pinned) then
        pieces[1] = { pinned[repo] and PIN or "", "WinterDashBadge", strwidth(PIN) }
      end
      pieces[#pieces + 1] = { repo }
      local state, spans = render_checkout_cell(sources[repo] or {})
      if state ~= "·" then
        pieces[#pieces + 1] = { " " }
        pieces[#pieces + 1] = { state, spans }
      end
      local w = 0
      for _, piece in ipairs(pieces) do
        w = w + math.max(piece[3] or 0, strwidth(piece[1]))
      end
      names[repo] = pieces
      repo_width = math.max(repo_width, w)
    end

    local titles, widths = {}, {}
    for _, env in ipairs(envs) do
      local pieces = {}
      local badge = extra.badges and extra.badges[env.name]
      if badge then
        pieces[1] = badge
        pieces[2] = { " " }
      end
      pieces[#pieces + 1] = { env.name:sub(1, 1):upper() .. env.name:sub(2), "WinterDashHeader" }
      local extensions = type(env.extensions) == "table" and env.extensions or {}
      local keys = vim.tbl_keys(extensions)
      table.sort(keys)
      for _, key in ipairs(keys) do
        pieces[#pieces + 1] = { " " .. extensions[key], "WinterDashBadge" }
      end
      local w = 0
      for _, piece in ipairs(pieces) do
        w = w + strwidth(piece[1])
      end
      w = math.max(12, w, strwidth(env.feature_branch or "—"))
      for _, wt in ipairs(env.worktrees or {}) do
        w = math.max(w, strwidth((render_worktree_cell(wt))))
      end
      titles[env.name], widths[env.name] = pieces, w
    end

    -- Columns are counted with the gap after them.
    local needed, comfortable = { repo_width + #SEP }, { REPO_WIDTH }
    for _, env in ipairs(envs) do
      needed[#needed + 1] = widths[env.name] + #SEP
      comfortable[#comfortable + 1] = COLUMN_WIDTH
    end
    local relaxed = M.relax(needed, comfortable, (extra.width or 0) - 2)
    repo_width = relaxed[1] - #SEP
    for index, env in ipairs(envs) do
      widths[env.name] = relaxed[index + 1] - #SEP
    end

    put("  ")
    put("Repositories", "WinterDashHeader", repo_width)
    for _, env in ipairs(envs) do
      put(SEP)
      put_pieces(titles[env.name], widths[env.name], { kind = "env", env = env.name })
    end
    finish()
    put("", nil, repo_width + 2)
    for _, env in ipairs(envs) do
      put(SEP)
      put(env.feature_branch or "—", "WinterDashHeader", widths[env.name])
    end
    finish()

    for _, repo in ipairs(repos) do
      put("  ")
      put_pieces(names[repo], repo_width, { kind = "repo", repo = repo })
      for _, env in ipairs(envs) do
        put(SEP)
        local wt = by_env[env.name][repo]
        if wt then
          local str, spans = render_worktree_cell(wt)
          -- A lone tracking marker starts with the space that separates it from counts.
          local lead = #str:match("^ *")
          for _, span in ipairs(spans) do
            span[1], span[2] = math.max(0, span[1] - lead), span[2] - lead
          end
          put(str:sub(lead + 1), spans, widths[env.name], { kind = "worktree", env = env.name, repo = repo })
        else
          put("-", nil, widths[env.name])
        end
      end
      finish()
    end
  end
  line("")

  local legend, legend_width = {}, 0
  for index, entry in ipairs(LEGEND) do
    vim.list_extend(legend, { { index > 1 and "  " or "" }, entry, { " " .. entry[3], "WinterDashClean" } })
  end
  for _, piece in ipairs(legend) do
    legend_width = legend_width + strwidth(piece[1])
  end
  while #lines + 1 < (extra.height or 0) do
    line("")
  end
  put((" "):rep(math.max(2, math.floor(((extra.width or 0) - legend_width) / 2))))
  for _, piece in ipairs(legend) do
    put(piece[1], piece[2])
  end
  finish()

  return { lines = lines, cells = cells, highlights = highlights }
end

---Build display lines from a decoded status table.
---
--- Backward-compatible wrapper around `M.build_grid` used by pre-Phase-4
--- callers (including the Phase 2/3 tests). Phase 4 and later consumers
--- should call `M.build_grid` directly to also receive cell coordinates and
--- highlight spans.
---
---@param status table decoded ws status document
---@return string[]
function M.build_lines(status)
  local grid = M.build_grid(status)
  return grid.lines
end

-- ---------------------------------------------------------------------------
-- Buffer management
-- ---------------------------------------------------------------------------

---Return a valid dashboard bufnr, (re)creating it if needed.
---@return integer bufnr
local function ensure_buf()
  -- Reuse if valid.
  if _bufnr and vim.api.nvim_buf_is_valid(_bufnr) then
    return _bufnr
  end

  -- Create a new scratch buffer.
  local bufnr = vim.api.nvim_create_buf(false, true)
  -- Give it the stable name; if another buffer already holds that name this
  -- pcall fails silently and we keep the numeric fallback.
  if not pcall(vim.api.nvim_buf_set_name, bufnr, BUF_NAME) then
    pcall(vim.api.nvim_buf_set_name, bufnr, BUF_NAME .. "#" .. bufnr)
  end

  vim.bo[bufnr].buftype = "nofile"
  vim.bo[bufnr].modifiable = false
  vim.bo[bufnr].swapfile = false
  vim.bo[bufnr].bufhidden = "hide"
  vim.bo[bufnr].filetype = "winter_dashboard"

  _bufnr = bufnr
  return bufnr
end

---The directory of a cell's checkout or environment.
---@param cell Winter.DashCell
---@return string|nil
local function path_of(cell)
  if not _root then
    return nil
  end
  local label = label_of(cell)
  -- Standalone checkouts live wherever the config puts them, so the CLI tells.
  if cell.kind == "standalone" then
    return _paths[label]
  end
  return _root .. "/" .. label
end

---Whether two cells stand for the same thing, across renders.
local function same(a, b)
  return a and b and a.kind == b.kind and a.env == b.env and a.repo == b.repo
end

---Return what the dashboard cursor is on, or nil before the first render.
---@param bufnr? integer dashboard buffer number (defaults to the current one)
---@return winter.Selection|nil
function M.get_selection(bufnr)
  if not _selected or (bufnr and bufnr ~= _bufnr) then
    return nil
  end
  return {
    kind = _selected.kind,
    env = _selected.env,
    repo = _selected.repo,
    label = label_of(_selected),
    path = path_of(_selected),
  }
end

-- ---------------------------------------------------------------------------
-- Search
-- ---------------------------------------------------------------------------

---Put the number of matches, out of everything there is, in the search box.
local function draw_prompt()
  local buf = _view and _view.prompt_buf
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.api.nvim_buf_clear_namespace(buf, NS_PROMPT, 0, -1)
  local shown = _query:find("%S") and #_matches or #_cells
  vim.api.nvim_buf_set_extmark(buf, NS_PROMPT, 0, 0, {
    virt_text = { { ("%d/%d "):format(shown, #_cells), shown > 0 and "WinterDashTotals" or "WinterDashDirty" } },
    virt_text_pos = "right_align",
  })
end

---Find the cells that match the query and mark them.
local function update_matches()
  local texts = {}
  for index, cell in ipairs(_cells) do
    texts[index] = cell.kind == "repo" and cell.repo or label_of(cell)
  end
  local ranked = require("winter.search").match(_query, texts)
  _best = ranked[1] and _cells[ranked[1]]
  -- Stepping goes through them as they read: top to bottom, left to right.
  _matches = vim.tbl_map(function(index)
    return _cells[index]
  end, ranked)
  table.sort(_matches, function(a, b)
    if a.row ~= b.row then
      return a.row < b.row
    end
    return a.col_start < b.col_start
  end)
  vim.api.nvim_buf_clear_namespace(_bufnr, NS_MATCH, 0, -1)
  for _, cell in ipairs(_matches) do
    vim.api.nvim_buf_set_extmark(
      _bufnr,
      NS_MATCH,
      cell.row,
      cell.col_start,
      { end_col = cell.col_end, hl_group = "WinterDashMatch", priority = 150 }
    )
  end
end

-- ---------------------------------------------------------------------------
-- Selection
-- ---------------------------------------------------------------------------

---Draw the service pane, with the selected environment marked and in view.
local function draw_services()
  if not _view or not vim.api.nvim_win_is_valid(_view.services) then
    return
  end
  local buf = _view.services_buf
  -- An error is a sentence to read in full; the table keeps its columns.
  for _, option in ipairs({ "wrap", "linebreak", "breakindent" }) do
    vim.wo[_view.services][0][option] = not _services
  end
  if not _services then
    local canvas = require("winter.preview").canvas()
    for _, text in ipairs(vim.split(_services_err or "Reading…", "\n")) do
      canvas:add({ "  " .. text, "WinterDashClean" })
    end
    require("winter.preview").draw_buf(buf, canvas)
    return
  end
  local order = vim.tbl_map(function(env)
    return env.name
  end, _last_status and _last_status.environments or {})
  local canvas, _, items = require("winter.services").build(_services, order)
  _service_items = items
  local focused = vim.api.nvim_get_current_win() == _view.services
  if not focused and _selected and _selected.env then
    _service = { env = _selected.env }
  end
  local here
  for _, item in ipairs(items) do
    if _service and item.env == _service.env and item.service == _service.service then
      here = item
    end
  end
  here = here or items[1]
  _service = here and { env = here.env, service = here.service }
  require("winter.preview").draw_buf(buf, canvas)
  vim.api.nvim_buf_clear_namespace(buf, NS_SELECTION, 0, -1)
  if not here then
    return
  end
  vim.api.nvim_buf_set_extmark(buf, NS_SELECTION, here.line, 0, {
    end_row = here.line + 1,
    hl_group = focused and "WinterDashSelection" or "WinterDashSelectionInactive",
    hl_eol = true,
    priority = 100,
  })
  local last = here.line
  if not here.service then
    -- A whole scope: its services too, when they fit.
    for _, item in ipairs(items) do
      last = item.env == here.env and math.max(last, item.line) or last
    end
  end
  vim.api.nvim_win_set_cursor(_view.services, { last + 1, 0 })
  vim.api.nvim_win_set_cursor(_view.services, { here.line + 1, 0 })
end

---Select a cell: highlight it, tell listeners, and bring its services into view.
---@param cell Winter.DashCell|nil
---@param redraw? boolean the buffer was rewritten, so draw even the same cell
local function select(cell, redraw)
  if not cell then
    return
  end
  local changed = not same(cell, _selected)
  local env_changed = not _selected or cell.env ~= _selected.env
  _selected = cell
  if not changed and not redraw then
    return
  end
  vim.api.nvim_buf_clear_namespace(_bufnr, NS_SELECTION, 0, -1)
  pcall(vim.api.nvim_buf_set_extmark, _bufnr, NS_SELECTION, cell.row, cell.col_start, {
    end_col = cell.col_end,
    hl_group = "WinterDashSelection",
    priority = 200,
  })
  -- A standalone's row is one thing, selected from edge to edge. In the grid the keys
  -- act on the cell, repo names included, and the rest of its row only guides the eye.
  local whole = cell.kind == "standalone"
  if cell.kind ~= "env" then
    -- Not a line_hl_group: that paints over the cell, whatever the priorities.
    pcall(vim.api.nvim_buf_set_extmark, _bufnr, NS_SELECTION, cell.row, 0, {
      end_row = cell.row + 1,
      hl_group = whole and "WinterDashSelection" or "WinterDashRow",
      hl_eol = true,
      priority = 100,
    })
  end
  draw_prompt()
  if env_changed then
    draw_services()
  end
  if changed then
    vim.api.nvim_exec_autocmds("User", {
      pattern = "WinterDashboardSelectionChanged",
      data = { buf = _bufnr, selection = M.get_selection() },
    })
  end
end

-- 'guicursor' before the grid hid the cursor, and while it does.
local _cursor, _hidden_cursor = nil, nil

---Hide the cursor, or bring it back. On the grid the selection is the cursor. The
--- command line keeps its own.
---@param hide boolean
local function hide_cursor(hide)
  if hide and not _cursor then
    _cursor = vim.o.guicursor
    vim.o.guicursor = (_cursor ~= "" and _cursor .. "," or "") .. "n-v-ve-o-sm:WinterDashCursor"
    _hidden_cursor = vim.o.guicursor
  elseif not hide and _cursor then
    -- Leave it alone if something else has changed it since.
    if vim.o.guicursor == _hidden_cursor then
      vim.o.guicursor = _cursor
    end
    _cursor = nil
  end
end

---The status the grid shows, and a way to replace it: for tests.
function M._last_status_for_tests()
  return _last_status
end
---@param status table|nil nil empties the grid, as before the first read
function M._set_status_for_tests(status)
  _last_status = status
  if status then
    M._render()
  else
    _cells = {}
  end
end

---Use a services document as if it had just been read: for tests, where there is no CLI.
---@param json string
function M._set_services(json)
  _services_json, _services_err = json, nil
  _services = require("winter.services").parse(json)
  draw_services()
end

---Select another line among the services.
---@param delta integer how many selectable lines down; up when negative
---@param absolute? boolean go to the first (delta < 0) or the last line instead
local function step_service(delta, absolute)
  local at = 1
  for index, item in ipairs(_service_items) do
    if _service and item.env == _service.env and item.service == _service.service then
      at = index
    end
  end
  at = absolute and (delta < 0 and 1 or #_service_items) or at + delta
  local item = _service_items[math.max(1, math.min(#_service_items, at))]
  if item then
    _service = { env = item.env, service = item.service }
    draw_services()
  end
end

-- Present tense while it runs, past tense when done.
local VERBS = {
  up = { "Starting", "Started" },
  down = { "Stopping", "Stopped" },
  restart = { "Restarting", "Restarted" },
}

---Start, stop or restart what is selected among the services.
---@param verb "up"|"down"|"restart"
local function act_on_service(verb)
  local services = require("winter.services")
  if not _service then
    return
  end
  local pattern = services.pattern(_service)
  local words = VERBS[verb]
  vim.notify(("%s %s…"):format(words[1], pattern), vim.log.levels.INFO, { title = "winter services" })
  services.act(_root, _cfg, global_args(), verb, pattern, function(err)
    if err then
      vim.notify(("%s %s failed: %s"):format(words[1], pattern, err), vim.log.levels.WARN, { title = "winter services" })
    else
      vim.notify(("%s %s"):format(words[2], pattern), vim.log.levels.INFO, { title = "winter services" })
    end
    if _view then
      refresh_services()
    end
  end)
end

---Put the cursor on a cell and select it.
---@param cell Winter.DashCell|nil
---@param redraw? boolean
local function go_to(cell, redraw)
  if not cell then
    return
  end
  for _, win in ipairs(vim.fn.win_findbuf(_bufnr)) do
    pcall(vim.api.nvim_win_set_cursor, win, { cell.row + 1, cell.col_start })
  end
  select(cell, redraw)
end

---Move to another match of the query, wrapping around.
---@param delta integer 1 for the next, -1 for the previous
local function find(delta)
  if #_matches == 0 then
    return
  end
  local position = delta > 0 and 0 or 1
  for index, cell in ipairs(_matches) do
    position = same(cell, _selected) and index or position
  end
  go_to(_matches[(position + delta - 1) % #_matches + 1])
end

---Take what was typed in the search box, if that is new. Neovim reports changes
--- only once it has caught up with the keyboard, so keys pressed there call this
--- first: otherwise a quick <CR> would act on the selection before the search.
local function on_query()
  local lines = vim.api.nvim_buf_get_lines(_view.prompt_buf, 0, -1, false)
  local query = lines[1] or ""
  if #lines > 1 then
    -- Pasted lines, or one opened with o: a search is a single line.
    query = vim.trim(table.concat(lines, " "))
    vim.api.nvim_buf_set_lines(_view.prompt_buf, 0, -1, false, { query })
  end
  if query == _query then
    return
  end
  _query = query
  update_matches()
  -- Typed before the grid was there: its best match is taken when the grid arrives.
  _jump_pending = #_cells == 0 and query:find("%S") ~= nil
  go_to(_best)
  draw_prompt()
end

---Put an older or newer search in the box. Past the newest, it is empty again.
---@param delta integer
local function recall(delta)
  local at = math.min(#_history + 1, math.max(1, (_view.history_at or #_history + 1) + delta))
  _view.history_at = at
  local query = _history[at] or ""
  vim.api.nvim_buf_set_lines(_view.prompt_buf, 0, -1, false, { query })
  vim.api.nvim_win_set_cursor(_view.prompt, { 1, #query })
  on_query()
end

---Move the selection several rows, staying in its column.
---@param direction integer 1 for down, -1 for up
---@param distance "one"|"half"|"all" a row, half of what the window shows, or all the way
local function move_rows(direction, distance)
  local count = #_cells
  if distance == "one" then
    count = vim.v.count1
  elseif distance == "half" then
    count = math.floor(vim.api.nvim_win_get_height(_view.grid) / 2)
  end
  local cell = _selected
  for _ = 1, count do
    local next_cell = cell and M.step(_cells, cell, direction > 0 and "j" or "k")
    if not next_cell or same(next_cell, cell) then
      break
    end
    cell = next_cell
  end
  go_to(cell)
end

---Scroll the services by half their height, from any pane.
---@param direction integer
local function scroll_services(direction)
  vim.api.nvim_win_call(_view.services, function()
    vim.cmd.normal({ vim.keycode(direction > 0 and "<C-d>" or "<C-u>"), bang = true })
  end)
end

-- Put the floating panes where the screen and the toggles want them.
local place_panes

---Close the dashboard and everything that lives with it. The grid buffer stays.
--- A file that was opened in one of its windows stays too: in its tab, or in the
--- window behind when the dashboard floats.
function M.close()
  pcall(vim.api.nvim_clear_autocmds, { group = GROUP })
  hide_cursor(false)
  require("winter.help").close()
  if _view and _query:find("%S") and _history[#_history] ~= _query then
    _history[#_history + 1] = _query
  end
  for _, timer in ipairs(_timers) do
    timer:stop()
    timer:close()
  end
  _timers = {}
  local view = _view
  _view = nil
  if not view then
    return
  end
  local ours = { [view.grid] = _bufnr, [view.prompt] = view.prompt_buf, [view.services] = view.services_buf }
  local foreign = nil
  for _, win in ipairs(vim.api.nvim_tabpage_is_valid(view.tab) and vim.api.nvim_tabpage_list_wins(view.tab) or {}) do
    local taken = ours[win] and ours[win] ~= vim.api.nvim_win_get_buf(win)
    if taken or (not view.float and not ours[win] and vim.api.nvim_win_get_config(win).relative == "") then
      foreign = win
    end
  end

  local current = vim.api.nvim_get_current_win()
  if current == view.prompt then
    if vim.api.nvim_get_mode().mode:sub(1, 1) == "i" and vim.api.nvim_win_is_valid(view.previous_win) then
      -- Insert mode ends in the window behind, and would step its cursor left.
      local buf = vim.api.nvim_win_get_buf(view.previous_win)
      local cursor = vim.api.nvim_win_get_cursor(view.previous_win)
      vim.api.nvim_create_autocmd("InsertLeave", {
        once = true,
        callback = function()
          if vim.api.nvim_get_current_win() == view.previous_win and vim.api.nvim_get_current_buf() == buf then
            pcall(vim.api.nvim_win_set_cursor, 0, cursor)
          end
        end,
      })
    end
    vim.cmd.stopinsert()
  end
  if view.float then
    if vim.api.nvim_win_is_valid(view.previous_win) then
      if foreign then
        vim.api.nvim_win_set_buf(view.previous_win, vim.api.nvim_win_get_buf(foreign))
      end
      if ours[current] then
        vim.api.nvim_set_current_win(view.previous_win)
      end
    end
  elseif not foreign and vim.api.nvim_get_current_tabpage() == view.tab then
    if vim.api.nvim_tabpage_is_valid(view.previous_tab) then
      vim.api.nvim_set_current_tabpage(view.previous_tab)
    end
  end
  if view.backdrop and vim.api.nvim_win_is_valid(view.backdrop) then
    vim.api.nvim_win_close(view.backdrop, true)
  end
  for win, buf in pairs(ours) do
    if vim.api.nvim_win_is_valid(win) and (view.float or vim.api.nvim_win_get_buf(win) == buf) then
      if not pcall(vim.api.nvim_win_close, win, true) then
        -- The last window of the editor cannot be closed.
        vim.api.nvim_win_set_buf(win, vim.api.nvim_create_buf(true, false))
      end
    end
  end
end

---Move to the pane in a direction. Floating panes are only reachable from each
--- other: at an edge nothing happens, rather than landing in a window behind.
---@param dir "h"|"j"|"k"|"l"
local function go_to_pane(dir)
  local view = _view
  if not view then
    return
  end
  local beside = view.beside
  local from = {
    [view.prompt] = { j = view.grid },
    [view.grid] = { k = view.prompt, [beside and "l" or "j"] = view.services },
    [view.services] = beside and { h = view.grid, k = view.prompt } or { k = view.grid },
  }
  local target = (from[vim.api.nvim_get_current_win()] or {})[dir]
  if target and not (target == view.services and view.services_hidden) then
    vim.api.nvim_set_current_win(target)
  end
end

---Spell a key one way, so that `<C-n>` and `<c-n>` are the same key.
local function normalize(key)
  return vim.fn.keytrans(vim.api.nvim_replace_termcodes(key, true, true, true))
end

---Install the buffer-local keys: movement between cells, then the actions of
--- `config.dashboard.keys` over the defaults. Keys that do not type anything work
--- in the search box too.
---@param bufnr integer
---@param prompt_buf integer
local function install_keymaps(bufnr, prompt_buf)
  local function map(key, fn, desc, buffer, mode)
    if buffer == prompt_buf then
      local action = fn
      fn = function()
        on_query()
        action()
      end
    end
    local opts = { buffer = buffer or bufnr, nowait = true, silent = true, desc = "Winter: " .. desc }
    vim.keymap.set(mode or "n", key, fn, opts)
  end
  for dir, arrow in pairs({ h = "<Left>", j = "<Down>", k = "<Up>", l = "<Right>" }) do
    local function move()
      for _ = 1, vim.v.count1 do
        go_to(_selected and M.step(_cells, _selected, dir))
      end
    end
    local desc = "move " .. ({ h = "left", j = "down", k = "up", l = "right" })[dir]
    map(dir, move, desc)
    -- The same with Ctrl, which also works while typing.
    map(("<C-%s>"):format(dir), move, desc, prompt_buf, { "n", "i" })
    if dir == "j" or dir == "k" then
      -- The box has one line, so in normal mode these are free.
      map(dir, move, desc, prompt_buf)
    end
    if _view.float then
      map(("<C-%s>"):format(dir), move, desc)
    end
    map(arrow, move, desc)
  end

  local function to_grid()
    vim.cmd.stopinsert()
    vim.api.nvim_set_current_win(_view.grid)
  end
  -- Insert mode ends as anywhere, leaving normal mode to edit the search with.
  map("<Esc>", M.close, "close", prompt_buf)
  map("q", M.close, "close", prompt_buf)
  map("/", to_grid, "go to the grid", prompt_buf)
  -- Neovim's window keys would reach the windows behind a float. In a tab they work.
  for _, dir in ipairs(_view.float and { "h", "j", "k", "l" } or {}) do
    local function move()
      go_to_pane(dir)
    end
    local desc = "go to the pane " .. ({ h = "left", j = "below", k = "above", l = "right" })[dir]
    for _, buf in ipairs({ bufnr, prompt_buf, _view.services_buf }) do
      map(("<C-w>%s"):format(dir), move, desc, buf)
      map(("<C-w><C-%s>"):format(dir), move, desc, buf)
    end
    -- Up and down select among the services; sideways leads out of there.
    if dir == "h" or dir == "l" then
      map(("<C-%s>"):format(dir), move, desc, _view.services_buf)
    end
  end
  -- As in the pickers: around the panes, from any of them.
  local function cycle()
    local order, current = { _view.prompt, _view.grid, _view.services }, vim.api.nvim_get_current_win()
    if _view.services_hidden then
      order[3] = nil
    end
    for index, win in ipairs(order) do
      if win == current then
        vim.api.nvim_set_current_win(order[index % #order + 1])
        return
      end
    end
  end
  for _, buf in ipairs({ bufnr, prompt_buf, _view.services_buf }) do
    -- In insert mode everywhere: it can outlast leaving the box by a key, and there
    -- an unmapped <A-w> is <Esc> and then w.
    map("<A-w>", cycle, "go to the next pane", buf, { "n", "i" })
    if _view.float then
      map("<C-w>w", cycle, "go to the next pane", buf)
      map("<C-w><C-w>", cycle, "go to the next pane", buf)
    end
  end
  -- The services have a selection of their own: a whole scope, or one service.
  local function service_step(delta, absolute)
    return function()
      step_service(delta * vim.v.count1, absolute)
    end
  end
  for keys, how in pairs({
    [{ "j", "<Down>", "<C-j>", "<C-e>", "<C-n>", "<Tab>" }] = { 1, false, "move down" },
    [{ "k", "<Up>", "<C-k>", "<C-y>", "<C-p>", "<S-Tab>" }] = { -1, false, "move up" },
    [{ "G" }] = { 1, true, "last row" },
    [{ "gg" }] = { -1, true, "first row" },
  }) do
    for _, key in ipairs(keys) do
      map(key, service_step(how[1], how[2]), how[3], _view.services_buf)
    end
  end
  for key, verb in pairs({ u = "up", d = "down", r = "restart", R = "restart" }) do
    map(key, function()
      act_on_service(verb)
    end, ({ up = "start", down = "stop", restart = "restart" })[verb] .. " services", _view.services_buf)
  end
  map("q", M.close, "close", _view.services_buf)
  map("<Esc>", M.close, "close", _view.services_buf)
  map("<Down>", function()
    find(1)
  end, "next match", prompt_buf, { "n", "i" })
  map("<Up>", function()
    find(-1)
  end, "previous match", prompt_buf, { "n", "i" })

  ---@param fresh? boolean clear the search first
  local function to_search(fresh)
    if fresh then
      vim.api.nvim_buf_set_lines(_view.prompt_buf, 0, -1, false, { "" })
      on_query()
    end
    vim.api.nvim_set_current_win(_view.prompt)
    vim.cmd.startinsert({ bang = true })
  end
  map("/", function()
    to_search(true)
  end, "new search", _view.services_buf)
  map("i", function()
    to_search()
  end, "search", _view.services_buf)

  local function toggle_services()
    if not _view.float then
      return
    end
    _view.services_hidden = not _view.services_hidden
    if _view.services_hidden and vim.api.nvim_get_current_win() == _view.services then
      vim.api.nvim_set_current_win(_view.grid)
    end
    place_panes()
  end
  local function maximize()
    if _view.float then
      _view.maximized = not _view.maximized
      place_panes()
    end
  end
  local function help()
    require("winter.help").toggle(vim.wo[_view.grid].winhighlight)
  end
  map("?", help, "help", _view.services_buf)
  -- Ctrl-? as a GUI sends it: Ctrl with ?. Mapped directly, since normalizing it would
  -- turn it into the DEL that terminals send for Backspace.
  for _, buf in ipairs({ bufnr, prompt_buf, _view.services_buf }) do
    map("<C-?>", help, "help", buf, buf == prompt_buf and { "n", "i" } or "n")
  end
  map("<A-m>", maximize, "maximize", _view.services_buf)
  map("<A-p>", toggle_services, "toggle services", _view.services_buf)
  -- Keys of the grid that also work in the box, in normal mode.
  local also_in_box = { gg = true, G = true, ["?"] = true }

  local actions = require("winter.actions")
  local keys = {}
  for _, set in ipairs({ actions.default_keys, _cfg.dashboard.keys or {} }) do
    for key, action in pairs(set) do
      keys[normalize(key)] = action
    end
  end
  for key, action in pairs(keys) do
    local fn = type(action) == "string" and actions[action] or action
    if type(fn) == "function" then
      local function run()
        local sel = M.get_selection()
        -- Leaving must work even when there is nothing to select.
        if not sel and action ~= "close" and action ~= "refresh" and action ~= "tui" then
          return
        end
        fn(sel, {
          cfg = _cfg,
          opts = _opts,
          root = _root,
          status = _last_status,
          close = M.close,
          refresh = function()
            M.refresh(_cfg, _opts, _runner)
            refresh_services()
          end,
          find = find,
          advance = function(delta)
            if _query:find("%S") then
              find(delta)
            else
              go_to(_selected and M.step(_cells, _selected, delta > 0 and "j" or "k"))
            end
          end,
          search = to_search,
          rows = move_rows,
          scroll_services = scroll_services,
          maximize = maximize,
          toggle_services = toggle_services,
          history = recall,
          help = help,
        })
      end
      local desc = type(action) == "string" and action:gsub("_", " ") or "custom action"
      map(key, run, desc)
      if key == "<CR>" then
        -- <CR> in the box goes to the grid, on the best match if there is one, where
        -- single letters are keys again; there, the next one acts on the selection.
        map(key, to_grid, "go to the grid", prompt_buf, { "n", "i" })
      elseif key:find("^<[CMDST]%-") or key == "<Tab>" then
        map(key, run, desc, prompt_buf, { "n", "i" })
      elseif also_in_box[key] then
        map(key, run, desc, prompt_buf)
      end
    elseif action ~= false then
      vim.notify(("winter.nvim: unknown dashboard action %q"):format(tostring(action)), vim.log.levels.WARN)
    end
  end

  for _, buf in ipairs({ bufnr, prompt_buf, _view.services_buf }) do
    require("winter.keys").isolate(buf)
  end

  vim.api.nvim_buf_create_user_command(bufnr, "WinterDashboardDiff", function(command)
    local scope, mode = command.fargs[1] or "repo", command.fargs[2] or "branch"
    if scope ~= "repo" and scope ~= "env" then
      vim.notify("WinterDashboardDiff: scope must be repo or env", vim.log.levels.ERROR)
      return
    end
    require("winter").dashboard_diff({ scope = scope, mode = mode })
  end, {
    nargs = "*",
    desc = "Open diff for dashboard selection: [repo|env] [branch|uncommitted|staged]",
    complete = function(lead, command_line)
      local position = #vim.split(command_line, "%s+") - 1
      local choices = position == 1 and { "repo", "env" }
        or position == 2 and { "branch", "uncommitted", "staged" }
        or {}
      return vim.tbl_filter(function(choice)
        return vim.startswith(choice, lead)
      end, choices)
    end,
  })
end

---Write lines and highlights into the dashboard buffer.
--- Discipline: modifiable=true → set_lines → set extmarks → modifiable=false.
---@param bufnr integer
---@param grid Winter.DashGrid
local function write_grid(bufnr, grid)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  local ok_mod = pcall(function()
    vim.bo[bufnr].modifiable = true
  end)
  if not ok_mod then
    return
  end

  pcall(vim.api.nvim_buf_set_lines, bufnr, 0, -1, false, grid.lines)

  -- Clear and re-apply content extmark highlights.
  local ns = NS
  pcall(vim.api.nvim_buf_clear_namespace, bufnr, ns, 0, -1)
  for _, hl in ipairs(grid.highlights) do
    pcall(
      vim.api.nvim_buf_set_extmark,
      bufnr,
      ns,
      hl.row,
      hl.col_start,
      { end_col = hl.col_end, hl_group = hl.hl_group }
    )
  end

  pcall(function()
    vim.bo[bufnr].modifiable = false
  end)

  -- Stay on the same thing; when it is gone, on whatever took its place.
  local target, first
  for _, cell in ipairs(grid.cells) do
    if same(cell, _selected) then
      target = cell
    end
    if not first and cell.kind == "worktree" then
      first = cell
    end
  end
  if not target and _selected and _selected.row then
    target = M.cell_at(grid.cells, _selected.row, _selected.col_start)
  end
  update_matches()
  -- A search typed before the grid was there takes the selection to its best match,
  -- once. Later redraws keep wherever the selection has moved since.
  if _jump_pending and _best then
    target = _best
  end
  _jump_pending = false
  go_to(target or first or grid.cells[1], true)
end

---Draw the last status again.
function M._render()
  if not _last_status or not _bufnr or not vim.api.nvim_buf_is_valid(_bufnr) then
    return
  end
  local win = _view and vim.api.nvim_win_is_valid(_view.grid) and _view.grid
  _extra.width = win and vim.api.nvim_win_get_width(win) or nil
  _extra.height = win and vim.api.nvim_win_get_height(win) or nil
  local grid = M.build_grid(_last_status, _extra)
  _cells = grid.cells
  write_grid(_bufnr, grid)
end

-- ---------------------------------------------------------------------------
-- Windows
-- ---------------------------------------------------------------------------

---The colors of a pane: those of a snacks picker, whatever the theme makes of them.
--- Always set, even to nothing, because a window otherwise inherits the colors that
--- another plugin gave the window it was opened from.
---@param float boolean
---@return string winhighlight
local function pane_colors(float)
  -- Asking for the picker's colors also defines its groups.
  local ok = pcall(function()
    require("snacks").picker.highlight.winhl("SnacksPicker")
  end)
  if not float or not ok then
    return ""
  end
  -- Through groups of our own: SnacksPicker links to NormalFloat, and mapping
  -- NormalFloat straight back to it paints nothing at all.
  local map = {}
  for group, snacks in pairs({ NormalFloat = "", FloatBorder = "Border", FloatTitle = "Title" }) do
    vim.api.nvim_set_hl(0, "WinterDash" .. group, { link = "SnacksPicker" .. snacks, default = true })
    map[#map + 1] = ("%s:WinterDash%s"):format(group, group)
  end
  return table.concat(map, ",")
end

---Light up the border and title of the pane that has the keyboard, and darken the
--- other panes.
local function draw_focus()
  local view = _view
  local current = vim.api.nvim_get_current_win()
  local colors = pane_colors(view.float)
  local lit, dim = "", "Normal:WinterDashInactive,NormalNC:WinterDashInactive"
  if view.float then
    lit = colors:gsub("FloatBorder:%a+", ""):gsub("FloatTitle:%a+", "")
      .. ",FloatBorder:WinterDashFocus,FloatTitle:WinterDashFocus"
    dim = colors:gsub("NormalFloat:%a+", "") .. ",NormalFloat:WinterDashInactive"
    lit, dim = vim.trim(lit):gsub(",+", ","):gsub("^,", ""), dim:gsub(",+", ","):gsub("^,", "")
  end
  for _, pane in ipairs({ "prompt", "grid", "services" }) do
    if vim.api.nvim_win_is_valid(view[pane]) then
      vim.wo[view[pane]][0].winhighlight = view[pane] == current and lit or dim
    end
  end
end

---Set options on a window for the buffer it shows now, so that they do not stick
--- when another buffer is opened there.
---@param win integer
---@param options table<string, any>
local function set_options(win, options)
  local all = {
    wrap = false,
    number = false,
    relativenumber = false,
    signcolumn = "no",
    foldcolumn = "0",
    statuscolumn = "",
    cursorline = false,
    list = false,
    spell = false,
    colorcolumn = "",
    fillchars = "eob: ",
  }
  for name, value in pairs(vim.tbl_extend("force", all, options)) do
    vim.wo[win][0][name] = value
  end
end

---A scratch buffer that goes away with its window.
---@param name string
---@param filetype string
---@return integer
local function scratch(name, filetype)
  local buf = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, buf, name)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = filetype
  return buf
end

---@class Winter.DashPlace
---@field row integer
---@field col integer
---@field width integer
---@field height integer

---Place the floating panes: a box with the search line, a rule and the grid, and a
--- box with the services, beside it or below it on a narrow screen.
---@param columns integer
---@param lines integer
---@param size { width: number, height: number } fractions of the editor, or cells when above 1
---@param alone? boolean without the services
---@return { prompt: Winter.DashPlace, grid: Winter.DashPlace, services: Winter.DashPlace, beside: boolean }
function M.layout(columns, lines, size, alone)
  local function cells(value, available)
    return math.min(available, math.floor(value <= 1 and available * value or value))
  end
  local width, height = cells(size.width, columns), cells(size.height, lines)
  local row, col = math.floor((lines - height) / 2), math.floor((columns - width) / 2)
  local beside = width >= 120
  local main = { width = width, height = height }
  local services = { row = row, col = col, width = width - 2, height = height - 2 }
  if alone then
    services.height = math.max(1, services.height)
  elseif beside then
    main.width = width - SERVICES_WIDTH - 2
    services.col, services.width = col + main.width, SERVICES_WIDTH
  else
    main.height = height - math.max(5, math.floor(height / 3))
    services.row, services.height = row + main.height, height - main.height - 2
  end
  return {
    beside = beside,
    -- Borders around a pane count as part of its box, not of its width and height.
    prompt = { row = row, col = col, width = main.width - 2, height = 1 },
    grid = { row = row + 3, col = col, width = main.width - 2, height = math.max(1, main.height - 4) },
    services = services,
  }
end

---@return table layout see `M.layout`
local function current_layout()
  local size = _view and _view.maximized and { width = 1, height = 1 } or _cfg.dashboard.size
  return M.layout(vim.o.columns, vim.o.lines - vim.o.cmdheight, size, _view and _view.services_hidden)
end

-- The search line and the grid share a box, with one rule between them.
local BORDERS = {
  prompt = { "╭", "─", "╮", "│", "│", "─", "│", "│" },
  grid = { "", "", "", "│", "╯", "─", "╰", "│" },
  services = "rounded",
}
local TITLES = { prompt = " Winter Dashboard ", services = " Services " }

---@param layout table see `M.layout`
---@param pane "prompt"|"grid"|"services"
---@return table config for nvim_open_win
local function float_config(layout, pane)
  local place = layout[pane]
  return {
    relative = "editor",
    row = place.row,
    col = place.col,
    width = place.width,
    height = place.height,
    border = BORDERS[pane],
    title = TITLES[pane],
    title_pos = TITLES[pane] and "center" or nil,
    -- Below pickers and notifications.
    zindex = 40,
  }
end

function place_panes()
  local view, layout = _view, current_layout()
  view.beside = layout.beside
  for _, pane in ipairs({ "prompt", "grid", "services" }) do
    local config = float_config(layout, pane)
    config.hide = pane == "services" and view.services_hidden or false
    vim.api.nvim_win_set_config(view[pane], config)
  end
  if view.backdrop and vim.api.nvim_win_is_valid(view.backdrop) then
    local all = { relative = "editor", row = 0, col = 0, width = vim.o.columns, height = vim.o.lines }
    vim.api.nvim_win_set_config(view.backdrop, all)
  end
  M._render()
end

---Dim the editor behind the float, as pickers do. A transparent editor is left be:
--- there is no color to blend with.
---@return integer|nil win
local function open_backdrop()
  if not vim.o.termguicolors or not vim.api.nvim_get_hl(0, { name = "Normal", link = false }).bg then
    return nil
  end
  local win = vim.api.nvim_open_win(scratch("winter://backdrop", "winter_backdrop"), false, {
    relative = "editor",
    row = 0,
    col = 0,
    width = vim.o.columns,
    height = vim.o.lines,
    focusable = false,
    style = "minimal",
    zindex = 39,
  })
  vim.wo[win][0].winhighlight = "Normal:WinterDashBackdrop"
  vim.wo[win][0].winblend = 60
  return win
end

---Open the three panes, as floats or as the windows of a new tab.
---@param bufnr integer
local function open_view(bufnr)
  local float = _cfg.dashboard.position ~= "tab"
  local view = {
    float = float,
    beside = vim.o.columns >= 120,
    previous_tab = vim.api.nvim_get_current_tabpage(),
    previous_win = vim.api.nvim_get_current_win(),
    prompt_buf = scratch("winter://search", "winter_search"),
    services_buf = scratch("winter://services", "winter_services"),
  }
  vim.bo[view.prompt_buf].buftype = "nofile"
  -- Completion menus have nothing to offer here.
  vim.b[view.prompt_buf].completion = false

  if float then
    local layout = current_layout()
    view.beside = layout.beside
    view.backdrop = open_backdrop()
    view.grid = vim.api.nvim_open_win(bufnr, false, float_config(layout, "grid"))
    view.services = vim.api.nvim_open_win(view.services_buf, false, float_config(layout, "services"))
    view.prompt = vim.api.nvim_open_win(view.prompt_buf, true, float_config(layout, "prompt"))
  else
    vim.cmd(("tab sbuffer %d"):format(bufnr))
    view.grid = vim.api.nvim_get_current_win()
    view.prompt = vim.api.nvim_open_win(view.prompt_buf, true, { split = "above", win = view.grid, height = 1 })
    vim.wo[view.prompt][0].winfixheight = true
    view.services = vim.api.nvim_open_win(view.services_buf, false, {
      split = view.beside and "right" or "below",
      win = view.grid,
      width = view.beside and SERVICES_WIDTH or nil,
      height = not view.beside and math.max(3, math.floor(vim.o.lines / 3)) or nil,
    })
    vim.wo[view.services][0].winfixwidth = view.beside
    vim.api.nvim_win_set_height(view.prompt, 1)
  end
  local colors = pane_colors(float)
  set_options(view.grid, { sidescrolloff = 4, winhighlight = colors })
  set_options(view.prompt, { statuscolumn = "%#WinterDashPrompt# > ", winhighlight = colors })
  set_options(view.services, { winhighlight = colors })
  view.tab = vim.api.nvim_get_current_tabpage()
  vim.api.nvim_set_current_win(view.grid)
  -- A new window inherits a jump list, whose keys would bring other files in here.
  for _, pane in ipairs({ "prompt", "grid", "services" }) do
    vim.api.nvim_win_call(view[pane], function()
      vim.cmd.clearjumps()
    end)
  end
  _view = view
end

---Tie the windows together and follow the cursor.
---@param bufnr integer
local function watch_view(bufnr)
  local view = _view
  local function on(event, buffer, callback)
    vim.api.nvim_create_autocmd(event, { group = GROUP, buffer = buffer, callback = callback })
  end
  for _, buf in ipairs({ bufnr, view.prompt_buf, view.services_buf }) do
    -- Closing one window, or opening a file in it, ends the dashboard.
    on("BufWinLeave", buf, function()
      vim.schedule(function()
        if _view == view then
          M.close()
        end
      end)
    end)
  end
  vim.api.nvim_create_autocmd("WinEnter", {
    group = GROUP,
    callback = function()
      if _view == view then
        draw_focus()
      end
    end,
  })
  draw_focus()
  if view.float then
    -- Going to a window behind leaves the dashboard, as it does a picker.
    vim.api.nvim_create_autocmd("WinEnter", {
      group = GROUP,
      callback = function()
        vim.schedule(function()
          if
            _view == view
            and vim.api.nvim_get_current_tabpage() == view.tab
            and vim.api.nvim_win_get_config(0).relative == ""
          then
            M.close()
          end
        end)
      end,
    })
    vim.api.nvim_create_autocmd("VimResized", {
      group = GROUP,
      callback = function()
        place_panes()
      end,
    })
  end
  on("CursorMoved", bufnr, function()
    local cursor = vim.api.nvim_win_get_cursor(0)
    select(M.cell_at(_cells, cursor[1] - 1, cursor[2]))
  end)
  on("BufLeave", bufnr, function()
    hide_cursor(false)
  end)
  -- The services' selection is their cursor too.
  on("BufEnter", view.services_buf, function()
    hide_cursor(true)
    draw_services()
  end)
  on("BufLeave", view.services_buf, function()
    hide_cursor(false)
    vim.schedule(draw_services)
  end)
  -- A click selects the line, if it can be selected.
  on("CursorMoved", view.services_buf, function()
    local line = vim.api.nvim_win_get_cursor(0)[1] - 1
    for _, item in ipairs(_service_items) do
      if item.line == line and not (_service and item.env == _service.env and item.service == _service.service) then
        _service = { env = item.env, service = item.service }
        return draw_services()
      end
    end
  end)
  -- Coming back from a diff or another tab: things have probably changed.
  on("BufEnter", bufnr, function()
    hide_cursor(true)
    M.refresh(_cfg, _opts, _runner)
  end)
  on({ "TextChanged", "TextChangedI", "InsertLeave" }, view.prompt_buf, on_query)
  on("BufEnter", view.prompt_buf, function()
    vim.cmd.startinsert({ bang = true })
  end)
  on("BufLeave", view.prompt_buf, function()
    vim.cmd.stopinsert()
  end)
  -- <C-c> closes from insert mode, as in the pickers. Neovim may take it as an interrupt
  -- before any mapping, but it is the one way out that skips InsertLeave.
  local left = false
  on("InsertEnter", view.prompt_buf, function()
    left = false
  end)
  on("InsertLeave", view.prompt_buf, function()
    left = true
  end)
  vim.api.nvim_create_autocmd("ModeChanged", {
    group = GROUP,
    pattern = "i*:n",
    callback = function()
      vim.schedule(function()
        if _view == view and not left and vim.api.nvim_get_current_win() == view.prompt and vim.fn.mode() == "n" then
          M.close()
        end
      end)
    end,
  })
  -- Insert mode ends once the grid has focus, and steps the cursor left there, which
  -- can be another cell.
  on("InsertLeave", bufnr, function()
    local cursor = vim.api.nvim_win_get_cursor(0)
    pcall(vim.api.nvim_win_set_cursor, 0, { cursor[1], cursor[2] + 1 })
  end)
end

-- ---------------------------------------------------------------------------
-- Async fetch + render
-- ---------------------------------------------------------------------------

---Run a function on the main loop every `interval` milliseconds until the close.
---@param interval integer
---@param fn fun()
local function every(interval, fn)
  local timer = vim.uv.new_timer()
  if timer then
    _timers[#_timers + 1] = timer
    timer:start(interval, interval, vim.schedule_wrap(fn))
  end
end

---@return string[]
function global_args()
  return (_opts and _opts.winter_args) or _cfg.winter_args or {}
end

---Read service states; redraw only when they changed.
function refresh_services()
  local root = _root
  if _runner or _services_in_flight then
    return
  end
  _services_in_flight = true
  require("winter.services").fetch(root, _cfg, global_args(), function(json, err)
    _services_in_flight = false
    if root ~= _root or not _view then
      return
    end
    if json and json == _services_json then
      return
    end
    _services_json, _services_err = json, err
    _services = json and require("winter.services").parse(json) or nil
    _extra.badges = {}
    for _, scope in ipairs(_services or {}) do
      _extra.badges[scope.env] = require("winter.services").badge(scope)
    end
    draw_services()
    M._render()
  end)
end

---Parse `git status --porcelain=v2 --branch` into the shape of a standalone.
---@param repo string
---@param lines string[]
---@return table
function M.parse_checkout(repo, lines)
  local row = { repo = repo, ahead_origin = 0, behind_origin = 0, dirty = 0 }
  for _, text in ipairs(lines) do
    local ahead, behind = text:match("^# branch%.ab %+(%d+) %-(%d+)")
    if ahead then
      row.ahead_origin, row.behind_origin = tonumber(ahead), tonumber(behind)
    elseif text:find("^# branch%.head ") then
      row.branch = text:match("^# branch%.head (.*)")
    elseif text:sub(1, 1) ~= "#" then
      row.dirty = row.dirty + 1
    end
  end
  return row
end

---Read what the status document leaves out: where standalones are, their latest
--- commits, and the state of the workspace repo itself.
local function load_extra()
  local root = _root
  if _runner then
    return
  end
  require("winter.worktrees").fetch_async(root, _cfg, global_args(), function(items)
    vim.schedule(function()
      if root ~= _root then
        return
      end
      local name = vim.fs.basename(root)
      local paths, commits, repo = { [name] = root }, {}, nil
      for _, item in ipairs(items or {}) do
        paths[item.label] = item.path
      end
      _paths = paths

      local pending = 1
      local function done()
        pending = pending - 1
        if pending == 0 then
          vim.schedule(function()
            if root == _root then
              _extra.commits, _extra.workspace = commits, repo
              M._render()
            end
          end)
        end
      end
      local rows = vim.list_extend({ { repo = name } }, _last_status and _last_status.standalones or {})
      for _, row in ipairs(rows) do
        if paths[row.repo] then
          pending = pending + 1
          cli.run_git_async(paths[row.repo], { "log", "-1", "--format=%s" }, function(lines)
            commits[row.repo] = lines and lines[1]
            done()
          end)
        end
      end
      cli.run_git_async(root, { "status", "--porcelain=v2", "--branch" }, function(lines)
        repo = lines and M.parse_checkout(name, lines)
        done()
      end)
    end)
  end)
end

---Fetch `winter workspace status --json` and write the result into the buffer.
--- Safe to call at any time; skips silently when a fetch is already in flight.
---
--- Semantic non-zero exit code handling (dirty/ahead/behind workspace) is
--- delegated to `cli.run_status_async` — see that function for the rule.
--- Injected test runners are used verbatim (pre-normalised).
---
---@param cfg Winter.Config
---@param opts? { winter_args?: string[] }
---@param runner? fun(argv: string[], cwd: string, on_exit: fun(result: table))
function M.refresh(cfg, opts, runner)
  if _fetch_in_flight then
    return
  end

  -- Buffer must still exist for the refresh to mean anything.
  if not _bufnr or not vim.api.nvim_buf_is_valid(_bufnr) then
    return
  end

  local root = _root or workspace.find_root_from_context()
  if not root then
    return
  end

  opts = opts or {}
  local effective_global_args = opts.winter_args or (cfg and cfg.winter_args) or {}

  -- Use cli.run_status_async so a semantic non-zero exit (dirty/ahead/behind
  -- workspace) is treated as success. The shared normalisation rule lives in
  -- cli.run_status_async — see there for the canonical comment.
  _fetch_in_flight = true
  cli.run_status_async(root, cfg, effective_global_args, function(result, err)
    vim.schedule(function()
      _fetch_in_flight = false

      -- The dashboard moved to another workspace meanwhile.
      if _root and root ~= _root then
        M.refresh(_cfg, _opts, _runner)
        return
      end

      -- Buffer may have been wiped while the fetch was in flight.
      if not _bufnr or not vim.api.nvim_buf_is_valid(_bufnr) then
        return
      end

      if err then
        vim.notify("winter.dashboard: " .. err, vim.log.levels.ERROR)
        return
      end

      local status, parse_err = M.parse_status(result.stdout)
      if not status then
        vim.notify("winter.dashboard: " .. (parse_err or "bad JSON"), vim.log.levels.ERROR)
        return
      end

      -- Store status so dashboard quick-diff can reuse it without a CLI refetch.
      _last_status = status

      M.setup_highlights()
      M._render()
      if runner == nil then
        load_extra()
      end
      vim.api.nvim_exec_autocmds("User", { pattern = "WinterDashboardRefreshed", data = { buf = _bufnr } })
    end)
  end, runner)
end

-- ---------------------------------------------------------------------------
-- Toggle (primary entry point)
-- ---------------------------------------------------------------------------

---Toggle the dashboard: open it, return to it from another tab, or close it when
--- it is already in front.
---
--- The grid buffer is kept between uses, so reopening shows the last known state
--- at once while a refresh runs.
---
---@param cfg Winter.Config
---@param opts? { winter_args?: string[] }
---@param runner? fun(argv: string[], cwd: string, on_exit: fun(result: table))
function M.open(cfg, opts, runner)
  -- Snapshot for the timer callbacks.
  _cfg = cfg
  _opts = opts
  _runner = runner

  if _view and vim.api.nvim_get_current_tabpage() == _view.tab then
    M.close()
    return
  end

  local root = workspace.find_root_from_context()
  if _view then
    if not root or root == _root then
      vim.api.nvim_set_current_tabpage(_view.tab)
      vim.api.nvim_set_current_win(_view.grid)
      return
    end
    M.close()
  end
  if not root then
    vim.notify("winter.nvim: not inside a winter workspace", vim.log.levels.WARN)
    return
  end

  local bufnr = ensure_buf()
  if root ~= _root then
    _root, _paths, _extra, _cells = root, {}, {}, {}
    _selected, _last_status = nil, nil
    _services, _services_json, _services_err = nil, nil, nil
    vim.bo[bufnr].modifiable = true
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "", "  Reading status…" })
    vim.bo[bufnr].modifiable = false
  end
  _query, _matches = "", {}
  M.setup_highlights()
  open_view(bufnr)
  install_keymaps(bufnr, _view.prompt_buf)
  watch_view(bufnr)
  draw_prompt()
  draw_services()
  M._render()
  -- The dashboard is for getting around, so it opens on the grid; / starts a search.
  vim.api.nvim_set_current_win(_view.grid)

  every(REFRESH_INTERVAL_MS, function()
    M.refresh(_cfg, _opts, _runner)
  end)
  every(SERVICES_INTERVAL_MS, refresh_services)
  M.refresh(cfg, opts, runner)
  refresh_services()

  vim.api.nvim_exec_autocmds("User", { pattern = "WinterDashboardOpened", data = { buf = bufnr } })
end

return M
