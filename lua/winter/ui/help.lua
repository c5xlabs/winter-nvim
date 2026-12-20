---@mod winter.ui.help The list of keys of the current pane
---@brief [[
--- Lists the keys of the current pane at the bottom of the editor, as `?` does in the
--- pickers. It reads the keymaps themselves, so configured keys are listed too.
---@brief ]]

local M = {}

local _win ---@type integer|nil

---Keys by what they do, in the order of the descriptions.
---@param keymaps table[] as from nvim_buf_get_keymap
---@return { [1]: string, [2]: string }[] keys and description
function M.entries(keymaps)
  local keys, order, seen = {}, {}, {}
  for _, keymap in ipairs(keymaps) do
    local desc = (keymap.desc or ""):match("^Winter: (.*)$")
    local id = desc and desc .. "\n" .. keymap.lhs
    if desc and not seen[id] then
      seen[id] = true
      if not keys[desc] then
        keys[desc] = {}
        order[#order + 1] = desc
      end
      table.insert(keys[desc], (keymap.lhs:gsub("^<M%-", "<A-")))
    end
  end
  table.sort(order)
  return vim.tbl_map(function(desc)
    table.sort(keys[desc])
    return { table.concat(keys[desc], " "), desc }
  end, order)
end

function M.close()
  if _win and vim.api.nvim_win_is_valid(_win) then
    vim.api.nvim_win_close(_win, true)
  end
  _win = nil
end

---Show the keys of the current buffer, or hide them again.
---@param winhighlight string
function M.toggle(winhighlight)
  if _win and vim.api.nvim_win_is_valid(_win) then
    return M.close()
  end
  local source = vim.api.nvim_get_current_buf()
  local keymaps = vim.api.nvim_buf_get_keymap(source, "n")
  vim.list_extend(keymaps, vim.api.nvim_buf_get_keymap(source, "i"))
  local entries = M.entries(keymaps)
  if #entries == 0 then
    return
  end
  local key_width, desc_width = 0, 0
  for _, entry in ipairs(entries) do
    key_width = math.max(key_width, vim.api.nvim_strwidth(entry[1]))
    desc_width = math.max(desc_width, vim.api.nvim_strwidth(entry[2]))
  end
  local cell = key_width + desc_width + 4
  local columns = math.max(1, math.floor((vim.o.columns - 4) / cell))
  local rows = math.ceil(#entries / columns)
  local canvas = require("winter.ui.canvas").canvas()
  for row = 1, rows do
    local pieces = {}
    for column = 0, columns - 1 do
      local entry = entries[column * rows + row]
      if entry then
        local indent = (" "):rep(key_width - vim.api.nvim_strwidth(entry[1]) + 1)
        pieces[#pieces + 1] = { indent .. entry[1], "WinterDashPrompt" }
        pieces[#pieces + 1] = { " " .. entry[2] .. (" "):rep(desc_width - vim.api.nvim_strwidth(entry[2]) + 2) }
      end
    end
    canvas:add(unpack(pieces))
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  require("winter.ui.canvas").draw_buf(buf, canvas)
  local width = math.min(vim.o.columns - 2, cell * math.min(columns, math.ceil(#entries / rows)))
  local height = math.min(rows, vim.o.lines - 4)
  _win = vim.api.nvim_open_win(buf, false, {
    relative = "editor",
    row = math.max(0, vim.o.lines - vim.o.cmdheight - height - 3),
    col = math.floor((vim.o.columns - width - 2) / 2),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    title = " Keys ",
    title_pos = "center",
    focusable = false,
    zindex = 45,
  })
  vim.wo[_win][0].winhighlight = winhighlight
  vim.wo[_win][0].wrap = false
  vim.api.nvim_create_autocmd("BufLeave", { buffer = source, once = true, callback = M.close })
end

return M
