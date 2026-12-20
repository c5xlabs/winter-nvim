---@mod winter.preview Shared drawing for the pickers' preview panes
---@brief [[
--- A canvas collects lines and highlight spans without touching the UI, so
--- layouts stay pure and testable. `draw` puts a finished canvas on screen.
---@brief ]]

local M = {}

local ns = vim.api.nvim_create_namespace("winter_preview")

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
---@param log_lines string[]|nil lines of `git log` in `M.LOG_FORMAT`
function Canvas:add_commits(log_lines)
  if not log_lines or #log_lines == 0 then
    return
  end
  self:add({ "" })
  self:add({ "Recent commits", "Title" })
  for _, line in ipairs(log_lines) do
    local hash, age, subject = line:match("^([^\t]*)\t([^\t]*)\t(.*)$")
    if hash then
      self:add({ hash, "Identifier" }, { " " .. subject }, { "  " .. age, "Comment" })
    end
  end
end

M.LOG_FORMAT = "--format=%h%x09%cr%x09%s"

---Split a rendered status cell into canvas segments.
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
function M.draw(view, canvas)
  M.draw_buf(view.win.buf, canvas)
end

return M
