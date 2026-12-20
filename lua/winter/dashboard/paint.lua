---@mod winter.dashboard.paint Drawing into the dashboard's buffers
---@brief [[
--- Each kind of mark has a namespace of its own, so that redrawing one leaves the
--- others. Nothing here decides what is selected or matched; it draws it.
---@brief ]]

local canvas = require("winter.ui.canvas")
local services = require("winter.dashboard.services")

local M = {}

local NS = {
  grid = vim.api.nvim_create_namespace("winter_dashboard"),
  selection = vim.api.nvim_create_namespace("winter_dashboard_sel"),
  match = vim.api.nvim_create_namespace("winter_dashboard_match"),
  prompt = vim.api.nvim_create_namespace("winter_dashboard_prompt"),
}

---Replace the text of a buffer that is otherwise read-only.
---@param buf integer
---@param lines string[]
local function set_lines(buf, lines)
  vim.bo[buf].modifiable = true
  pcall(vim.api.nvim_buf_set_lines, buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

---Show a message in the grid instead of the grid.
---@param buf integer
---@param message string
function M.message(buf, message)
  set_lines(buf, { "", "  " .. message })
  vim.api.nvim_buf_clear_namespace(buf, NS.grid, 0, -1)
end

---Write the grid and its highlights.
---@param buf integer
---@param grid winter.DashGrid
function M.grid(buf, grid)
  set_lines(buf, grid.lines)
  vim.api.nvim_buf_clear_namespace(buf, NS.grid, 0, -1)
  for _, hl in ipairs(grid.highlights) do
    pcall(vim.api.nvim_buf_set_extmark, buf, NS.grid, hl.row, hl.col_start, {
      end_col = hl.col_end,
      hl_group = hl.hl_group,
    })
  end
end

---Mark the selected cell. A standalone is one thing, selected from edge to edge; in
--- the grid the keys act on a cell, and the rest of its row only guides the eye.
---@param buf integer
---@param cell winter.DashCell
function M.selection(buf, cell)
  vim.api.nvim_buf_clear_namespace(buf, NS.selection, 0, -1)
  pcall(vim.api.nvim_buf_set_extmark, buf, NS.selection, cell.row, cell.col_start, {
    end_col = cell.col_end,
    hl_group = "WinterDashSelection",
    priority = 200,
  })
  if cell.kind ~= "env" then
    -- A range to the end of the line, not a line_hl_group: that one paints over the
    -- cell, whatever the priorities.
    pcall(vim.api.nvim_buf_set_extmark, buf, NS.selection, cell.row, 0, {
      end_row = cell.row + 1,
      hl_group = cell.kind == "standalone" and "WinterDashSelection" or "WinterDashRow",
      hl_eol = true,
      priority = 100,
    })
  end
end

---Mark the cells a search matches.
---@param buf integer
---@param cells winter.DashCell[]
function M.matches(buf, cells)
  vim.api.nvim_buf_clear_namespace(buf, NS.match, 0, -1)
  for _, cell in ipairs(cells) do
    pcall(vim.api.nvim_buf_set_extmark, buf, NS.match, cell.row, cell.col_start, {
      end_col = cell.col_end,
      hl_group = "WinterDashMatch",
      priority = 150,
    })
  end
end

---Show how many cells are shown, out of all of them, at the end of the search line.
---@param buf integer
---@param shown integer
---@param total integer
function M.count(buf, shown, total)
  vim.api.nvim_buf_clear_namespace(buf, NS.prompt, 0, -1)
  vim.api.nvim_buf_set_extmark(buf, NS.prompt, 0, 0, {
    virt_text = { { ("%d/%d "):format(shown, total), shown > 0 and "WinterDashTotals" or "WinterDashDirty" } },
    virt_text_pos = "right_align",
  })
end

---@class winter.DashServicesPaint
---@field scopes winter.ServiceScope[]|nil nil until read, or when they cannot be
---@field err string|nil why there are none
---@field order string[] environment names, in the grid's order
---@field target winter.ServiceTarget|nil what is selected
---@field focused boolean whether the pane has the keyboard

---Draw the services and their selected line, which is brought into view.
---@param win integer
---@param buf integer
---@param what winter.DashServicesPaint
---@return winter.ServiceLine[] lines the lines that can be selected
---@return winter.ServiceLine|nil selected
function M.services(win, buf, what)
  -- An error is a sentence to read in full; the table keeps its columns.
  for _, option in ipairs({ "wrap", "linebreak", "breakindent" }) do
    vim.wo[win][0][option] = not what.scopes
  end
  vim.api.nvim_buf_clear_namespace(buf, NS.selection, 0, -1)
  if not what.scopes then
    local out = canvas.canvas()
    for _, text in ipairs(vim.split(what.err or "Reading…", "\n")) do
      out:add({ "  " .. text, "WinterDashClean" })
    end
    canvas.draw_buf(buf, out)
    return {}, nil
  end
  local out, lines = services.build(what.scopes, what.order)
  canvas.draw_buf(buf, out)
  local selected = services.resolve(lines, what.target)
  if selected then
    vim.api.nvim_buf_set_extmark(buf, NS.selection, selected.line, 0, {
      end_row = selected.line + 1,
      hl_group = what.focused and "WinterDashSelection" or "WinterDashSelectionInactive",
      hl_eol = true,
      priority = 100,
    })
    -- The last line first, so that all of a scope comes into view when it fits.
    vim.api.nvim_win_set_cursor(win, { services.last_line(lines, selected) + 1, 0 })
    vim.api.nvim_win_set_cursor(win, { selected.line + 1, 0 })
  end
  return lines, selected
end

return M
