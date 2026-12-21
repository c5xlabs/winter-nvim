---@mod winter.dashboard.layout Where the floating panes go
---@brief [[
--- Pure. One box holds the search line, a rule and the grid; the services are in a
--- box beside it, or below it on a narrow screen. Borders count as part of a box,
--- not of a pane's width and height.
---@brief ]]

local M = {}

-- The narrowest box of the search line and the grid, borders included, that the
-- services may stand beside.
local MIN_BOX = 40

---@class winter.DashPlace
---@field row integer
---@field col integer
---@field width integer
---@field height integer

---@class winter.DashLayout
---@field beside boolean the services are beside the grid, not below it
---@field prompt winter.DashPlace
---@field grid winter.DashPlace
---@field services winter.DashPlace

---@class winter.DashLayoutOpts
---@field services_width integer columns of the services box beside the grid
---@field beside_from integer editor columns from which the services go beside the grid
---@field alone? boolean without the services

---Place the panes.
---@param columns integer editor size
---@param lines integer
---@param size { width: number, height: number } fractions of the editor, or cells above 1
---@param opts winter.DashLayoutOpts
---@return winter.DashLayout
function M.place(columns, lines, size, opts)
  local function cells(value, available)
    return math.min(available, math.floor(value <= 1 and available * value or value))
  end
  local width, height = cells(size.width, columns), cells(size.height, lines)
  local row, col = math.floor((lines - height) / 2), math.floor((columns - width) / 2)
  -- Beside only where the box of the grid keeps a usable width.
  local beside = columns >= opts.beside_from and width - opts.services_width - 2 >= MIN_BOX
  local main = { width = width, height = height }
  local services = { row = row, col = col, width = math.max(1, width - 2), height = height - 2 }
  if opts.alone then
    services.height = math.max(1, services.height)
  elseif beside then
    main.width = width - opts.services_width - 2
    services.col, services.width = col + main.width, opts.services_width
  else
    main.height = height - math.max(5, math.floor(height / 3))
    services.row, services.height = row + main.height, height - main.height - 2
  end
  services.height = math.max(1, services.height)
  local inner = math.max(1, main.width - 2)
  return {
    beside = beside,
    prompt = { row = row, col = col, width = inner, height = 1 },
    grid = { row = row + 3, col = col, width = inner, height = math.max(1, main.height - 4) },
    services = services,
  }
end

-- The search line and the grid share a box, with one rule between them.
local BORDERS = {
  prompt = { "╭", "─", "╮", "│", "│", "─", "│", "│" },
  grid = { "", "", "", "│", "╯", "─", "╰", "│" },
  services = "rounded",
}

---The window config of a floating pane.
---@param layout winter.DashLayout
---@param pane "prompt"|"grid"|"services"
---@param title? string
---@return vim.api.keyset.win_config
function M.float_config(layout, pane, title)
  local place = layout[pane]
  return {
    relative = "editor",
    row = place.row,
    col = place.col,
    width = place.width,
    height = place.height,
    border = BORDERS[pane],
    title = title,
    title_pos = title and "center" or nil,
    -- Below pickers and notifications.
    zindex = 40,
  }
end

return M
