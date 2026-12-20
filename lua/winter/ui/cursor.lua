---@mod winter.ui.cursor Hiding the cursor where a selection stands in for it
---@brief [[
--- The cursor goes through 'guicursor' with a fully blended group, in the modes
--- that move around a buffer. The command line keeps its own cursor.
---@brief ]]

local M = {}

-- 'guicursor' from before it was hidden, and as it was set to hide it.
local saved, hidden = nil, nil

---Hide the cursor, or bring it back.
---@param hide boolean
function M.hide(hide)
  if hide and not saved then
    saved = vim.o.guicursor
    vim.o.guicursor = (saved ~= "" and saved .. "," or "") .. "n-v-ve-o-sm:WinterDashCursor"
    hidden = vim.o.guicursor
  elseif not hide and saved then
    -- Something else may have changed it since; then it is theirs.
    if vim.o.guicursor == hidden then
      vim.o.guicursor = saved
    end
    saved = nil
  end
end

---@return boolean
function M.is_hidden()
  return saved ~= nil
end

return M
