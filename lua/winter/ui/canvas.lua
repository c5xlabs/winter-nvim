---@mod winter.ui.canvas Lines with highlights, laid out before they are drawn
---@brief [[
--- A canvas collects lines and highlight spans without touching the UI, so
--- layouts stay pure and testable. `draw_buf` puts a finished canvas in a buffer.
---@brief ]]

local M = {}

local ns = vim.api.nvim_create_namespace("winter_canvas")

---@class winter.Canvas
---@field lines string[]
---@field spans table[] list of { row, col_start, col_end, hl_group }, 0-based byte offsets
local Canvas = {}
Canvas.__index = Canvas

---@return winter.Canvas
function M.canvas()
  return setmetatable({ lines = {}, spans = {} }, Canvas)
end

---Append one line built from segments, each `{ text, hl_group? }`.
---@param ... table
function Canvas:add(...)
  local text = ""
  for _, segment in ipairs({ ... }) do
    local start = #text
    text = text .. segment[1]
    if segment[2] then
      self.spans[#self.spans + 1] = { #self.lines, start, #text, segment[2] }
    end
  end
  self.lines[#self.lines + 1] = text
end

---Append a "Recent commits" section; nothing when there are none.
---@param commits winter.Commit[]|nil
function Canvas:add_commits(commits)
  if not commits or #commits == 0 then
    return
  end
  self:add({ "" })
  self:add({ "Recent commits", "Title" })
  for _, commit in ipairs(commits) do
    self:add({ commit.hash, "Identifier" }, { " " .. commit.subject }, { "  " .. commit.age, "Comment" })
  end
end

---Pad `text` with spaces to `width` display columns; wider text is left as it is.
---@param text string
---@param width integer
---@return string
function M.pad(text, width)
  return text .. (" "):rep(width - vim.api.nvim_strwidth(text))
end

---Split a status cell into canvas segments.
---@param cell winter.StatusCell
---@return table[] segments
function M.cell_segments(cell)
  local segments, pos = {}, 0
  for _, span in ipairs(cell.spans) do
    if span[1] > pos then
      segments[#segments + 1] = { cell.text:sub(pos + 1, span[1]) }
    end
    segments[#segments + 1] = { cell.text:sub(span[1] + 1, span[2]), span[3] }
    pos = span[2]
  end
  return segments
end

---Replace a scratch buffer's contents with a canvas.
---@param buf integer
---@param canvas winter.Canvas
function M.draw_buf(buf, canvas)
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, canvas.lines)
  vim.bo[buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, span in ipairs(canvas.spans) do
    vim.api.nvim_buf_set_extmark(buf, ns, span[1], span[2], { end_col = span[3], hl_group = span[4] })
  end
end

---Replace the contents of a snacks preview pane with a canvas.
---@param view snacks.picker.Preview
---@param canvas winter.Canvas
function M.draw_preview(view, canvas)
  M.draw_buf(view.win.buf, canvas)
end

return M
