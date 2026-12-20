---@mod winter.keys Keeping global mappings out of the dashboard
---@brief [[
--- Neovim cannot switch global mappings off for a buffer, so each one is covered by a
--- mapping local to the buffer. Global mappings are written for files; in the dashboard
--- they act on the windows behind it, or compete with its own keys.
---@brief ]]

local M = {}

---@param lhs string in <> notation
---@return integer number of keys
local function length(lhs)
  return #(lhs:gsub("<[^<>]+>", "x"))
end

---Whether a global mapping should keep working: winter's own commands, and keys that
--- only stand for another key, which the dashboard may well use.
---@param keymap table as from nvim_get_keymap
---@return boolean
function M.allowed(keymap)
  local rhs = keymap.rhs or ""
  if keymap.lhs:find("^<Plug>") or keymap.lhs:find("^<SNR>") then
    return true
  end
  if (rhs .. (keymap.desc or "")):find("[Ww]inter") then
    return true
  end
  return keymap.noremap == 0 and rhs ~= "" and length(rhs) == 1
end

---Cover the global mappings in a buffer. Call it after the buffer has its own keys.
---@param buf integer
function M.isolate(buf)
  for _, mode in ipairs({ "n", "i" }) do
    local own = {}
    for _, keymap in ipairs(vim.api.nvim_buf_get_keymap(buf, mode)) do
      if (keymap.desc or ""):find("^Winter: ") then
        own[keymap.lhsraw] = keymap
        own[keymap.lhsrawalt or keymap.lhsraw] = keymap
      end
    end
    local prefixes = {}
    for _, global in ipairs(vim.api.nvim_get_keymap(mode)) do
      local raw = global.lhsraw
      local first, rest = nil, nil
      for prefix, keymap in pairs(own) do
        if #raw > #prefix and vim.startswith(raw, prefix) and (not rest or #raw - #prefix < #rest) then
          first, rest = keymap, raw:sub(#prefix + 1)
        end
      end
      local rhs
      if own[raw] then
        rhs = nil
      elseif first and first.callback then
        -- Pressed quickly, the longer mapping would win, even over one with nowait. Take
        -- each key by itself.
        prefixes[first.lhsraw] = first
        rhs = function()
          first.callback()
          vim.api.nvim_feedkeys(rest, "im", false)
        end
      elseif mode == "n" and not M.allowed(global) then
        -- One key goes back to what it does in plain Neovim; a sequence does nothing.
        rhs = length(global.lhs) == 1 and global.lhs or "<Nop>"
      end
      if rhs then
        vim.keymap.set(mode, global.lhs, rhs, { buffer = buf, silent = true, desc = "Covers a global mapping" })
      end
    end
    -- Neovim looks at the latest mapping first, and stops there for one with nowait. So
    -- these have to come after the longer ones, or each press waits for 'timeoutlen'.
    for _, keymap in pairs(prefixes) do
      vim.keymap.del(mode, keymap.lhs, { buffer = buf })
      vim.keymap.set(mode, keymap.lhs, keymap.callback, {
        buffer = buf,
        nowait = true,
        silent = true,
        desc = keymap.desc,
      })
    end
  end
end

return M
