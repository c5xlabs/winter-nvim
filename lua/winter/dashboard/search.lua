---@mod winter.dashboard.search What the search box finds, and earlier searches
---@brief [[
--- Pure. A search selects its best match first; stepping then goes through every
--- match as they read, top to bottom and left to right.
---@brief ]]

local fuzzy = require("winter.dashboard.fuzzy")
local navigation = require("winter.dashboard.navigation")

local M = {}

---@class winter.DashMatches
---@field best winter.DashCell|nil the match to select first
---@field list winter.DashCell[] every match, in reading order

---Whether a query asks for anything.
---@param query string
---@return boolean
function M.is_blank(query)
  return not query:find("%S")
end

---The cells a query matches.
---@param query string
---@param cells winter.DashCell[]
---@return winter.DashMatches
function M.match(query, cells)
  local ranked = fuzzy.match(query, vim.tbl_map(navigation.search_text, cells))
  local list = vim.tbl_map(function(index)
    return cells[index]
  end, ranked)
  return { best = cells[ranked[1]], list = navigation.reading_order(list) }
end

---The one line a search is: pasted lines, or one opened with `o`, are joined.
---@param lines string[] of the search box
---@return string query
---@return boolean joined whether the lines had to be joined
function M.query_of(lines)
  if #lines > 1 then
    return vim.trim(table.concat(lines, " ")), true
  end
  return lines[1] or "", false
end

---@class winter.DashHistory Searches, oldest first, and where recalling them is.
---@field entries string[]
---@field at integer|nil
local History = {}
History.__index = History

---@return winter.DashHistory
function M.history()
  return setmetatable({ entries = {} }, History)
end

---Keep a search, unless it is blank or the same as the last one. Recalling starts
--- over from the newest.
---@param query string
function History:push(query)
  if not M.is_blank(query) and self.entries[#self.entries] ~= query then
    self.entries[#self.entries + 1] = query
  end
  self.at = nil
end

---An older (-1) or newer (1) search. Past the newest, it is empty again.
---@param delta integer
---@return string
function History:recall(delta)
  local newest = #self.entries + 1
  self.at = math.min(newest, math.max(1, (self.at or newest) + delta))
  return self.entries[self.at] or ""
end

return M
