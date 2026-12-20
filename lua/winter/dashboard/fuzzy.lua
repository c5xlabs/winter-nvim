---@mod winter.dashboard.fuzzy Fuzzy matching for the dashboard's search box
---@brief [[
--- A query matches when its letters appear in order, as in the pickers. Matches
--- are ranked by how few pieces the query breaks into, so "betacontext" finds
--- "beta/winter-context" as beta + context. Only the best kind of match is kept:
--- stepping through results should not visit accidental ones.
---@brief ]]

local M = {}

---Cost of matching one word: 2 per piece, 1 more for a piece that starts inside a
--- word. Also whether an equally cheap match reaches the end of the text.
---@param word string lower case
---@param text string lower case
---@return integer|nil cost, boolean at_end
local function cost_of(word, text)
  local inf = math.huge
  local previous = {}
  for i = 1, #word do
    local current, best_before = {}, i == 1 and 0 or inf
    for j = 1, #text do
      -- best_before: cheapest match of the earlier letters that ends before j - 1.
      if i > 1 and j > 2 then
        best_before = math.min(best_before, previous[j - 2])
      end
      current[j] = inf
      if text:byte(j) == word:byte(i) then
        local at_boundary = j == 1 or not text:sub(j - 1, j - 1):find("%w")
        local adjacent = i > 1 and j > 1 and previous[j - 1] or inf
        current[j] = math.min(adjacent, math.min(best_before, adjacent) + (at_boundary and 2 or 3))
      end
    end
    previous = current
  end
  local best = inf
  for j = 1, #text do
    best = math.min(best, previous[j])
  end
  if best == inf then
    return nil, false
  end
  return best, previous[#text] == best
end

---Rank texts against a query. Words separated by spaces match in any order.
---@param query string
---@param texts string[]
---@return integer[] indices into `texts`, best first; ties keep their order
function M.match(query, texts)
  local words = vim.split(query:lower(), "%s+", { trimempty = true })
  if #words == 0 then
    return {}
  end
  local found, cheapest = {}, math.huge
  for index, text in ipairs(texts) do
    local total, ends = 0, 0
    for _, word in ipairs(words) do
      local cost, at_end = cost_of(word, text:lower())
      if not cost then
        total = nil
        break
      end
      total = total + cost
      ends = at_end and 1 or ends
    end
    if total then
      cheapest = math.min(cheapest, total)
      found[#found + 1] = { index = index, cost = total, ends = ends }
    end
  end
  found = vim.tbl_filter(function(match)
    return match.cost == cheapest
  end, found)
  table.sort(found, function(a, b)
    if a.ends ~= b.ends then
      return a.ends > b.ends
    end
    return a.index < b.index
  end)
  return vim.tbl_map(function(match)
    return match.index
  end, found)
end

return M
