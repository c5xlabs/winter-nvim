---@mod winter.dashboard.navigation Cells of the grid, and moving between them
---@brief [[
--- Pure: cells are values, positions are byte offsets on 0-based lines.
---@brief ]]

local M = {}

---@class winter.DashCell A selectable stretch of the grid.
---@field kind "env"|"repo"|"worktree"|"standalone"
---@field env? string
---@field repo? string
---@field row integer 0-based line
---@field col_start integer byte offset
---@field col_end integer byte offset, exclusive
---@field vcol integer display column

---Where a cell lives, relative to the workspace root, as the pickers label it. A
--- repo name stands for the project's source checkout.
---@param cell winter.DashCell
---@return string
function M.label(cell)
  if cell.kind == "env" then
    return cell.env
  elseif cell.kind == "worktree" then
    return cell.env .. "/" .. cell.repo
  elseif cell.kind == "standalone" then
    return cell.repo
  end
  return "projects/" .. cell.repo
end

---The text a search matches a cell by.
---@param cell winter.DashCell
---@return string
function M.search_text(cell)
  return cell.kind == "repo" and cell.repo or M.label(cell)
end

---Whether two cells stand for the same thing, across renders.
---@param a winter.DashCell|nil
---@param b winter.DashCell|nil
---@return boolean
function M.same(a, b)
  return a ~= nil and b ~= nil and a.kind == b.kind and a.env == b.env and a.repo == b.repo
end

---The same thing among other cells: after a render, the cell for what was selected.
---@param cells winter.DashCell[]
---@param cell winter.DashCell|nil
---@return winter.DashCell|nil
function M.find(cells, cell)
  for _, candidate in ipairs(cells) do
    if M.same(candidate, cell) then
      return candidate
    end
  end
  return nil
end

---The cell at a position: the one under it, else the closest to its left on that
--- line, else the first on that line.
---@param cells winter.DashCell[]
---@param row integer
---@param col integer
---@return winter.DashCell|nil
function M.at(cells, row, col)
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

---The cell one step away, by display column; nil at the edge.
---@param cells winter.DashCell[]
---@param from winter.DashCell
---@param dir "h"|"j"|"k"|"l"
---@return winter.DashCell|nil
function M.step(cells, from, dir)
  local best, best_score
  local sign = (dir == "l" or dir == "j") and 1 or -1
  local sideways = dir == "h" or dir == "l"
  for _, cell in ipairs(cells) do
    local rows = (cell.row - from.row) * sign
    local cols = cell.vcol - from.vcol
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

---Up to `count` rows down (positive) or up, staying in the column; as far as there
--- are rows.
---@param cells winter.DashCell[]
---@param from winter.DashCell
---@param count integer
---@return winter.DashCell
function M.rows(cells, from, count)
  local cell = from
  for _ = 1, math.abs(count) do
    local next_cell = M.step(cells, cell, count > 0 and "j" or "k")
    if not next_cell then
      break
    end
    cell = next_cell
  end
  return cell
end

---Sort cells as they read: top to bottom, left to right.
---@param cells winter.DashCell[]
---@return winter.DashCell[] the same list
function M.reading_order(cells)
  table.sort(cells, function(a, b)
    if a.row ~= b.row then
      return a.row < b.row
    end
    return a.col_start < b.col_start
  end)
  return cells
end

---The cell `delta` places from `current` in a list, wrapping around. From outside
--- the list, the first step forward is its first cell, the first step back its last.
---@param list winter.DashCell[]
---@param current winter.DashCell|nil
---@param delta integer
---@return winter.DashCell|nil
function M.cycle(list, current, delta)
  if #list == 0 then
    return nil
  end
  local position = delta > 0 and 0 or 1
  for index, cell in ipairs(list) do
    position = M.same(cell, current) and index or position
  end
  return list[(position + delta - 1) % #list + 1]
end

return M
