---@mod winter.dashboard.view The dashboard's windows
---@brief [[
--- Three panes: the search box, the grid and the services. They float over the
--- editor, as a picker does, or are the windows of a tab of their own. This module
--- owns the windows: opening, placing, coloring and closing them, and moving between
--- them. What they show is drawn elsewhere.
---@brief ]]

local layout = require("winter.dashboard.layout")

local M = {}

---@alias winter.DashPane "prompt"|"grid"|"services"
local PANES = { "prompt", "grid", "services" }

---@class winter.DashViewOpts
---@field float boolean
---@field size { width: number, height: number }
---@field services_width integer
---@field beside_from integer
---@field title string

---@class winter.DashView
---@field opts winter.DashViewOpts
---@field float boolean
---@field beside boolean
---@field tab integer
---@field previous_tab integer
---@field previous_win integer
---@field backdrop integer|nil
---@field grid integer
---@field prompt integer
---@field services integer
---@field grid_buf integer
---@field prompt_buf integer
---@field services_buf integer
---@field services_hidden boolean
---@field maximized boolean
local View = {}
View.__index = View

---A scratch buffer that goes away with its window.
---@param name string
---@param filetype string
---@return integer
local function scratch(name, filetype)
  local buf = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, buf, name)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = filetype
  return buf
end

---Set options for the buffer a window shows now, so that they do not stick when
--- another buffer is opened there.
---@param win integer
---@param options table<string, any>
local function set_options(win, options)
  local all = {
    wrap = false,
    number = false,
    relativenumber = false,
    signcolumn = "no",
    foldcolumn = "0",
    statuscolumn = "",
    cursorline = false,
    list = false,
    spell = false,
    colorcolumn = "",
    fillchars = "eob: ",
  }
  for name, value in pairs(vim.tbl_extend("force", all, options)) do
    vim.wo[win][0][name] = value
  end
end

---The colors of a pane: those of a snacks picker, whatever the theme makes of them.
--- Always set, even to nothing: a window otherwise inherits the colors that another
--- plugin gave the window it was opened from.
---@param float boolean
---@return string winhighlight
function M.pane_colors(float)
  -- Asking for the picker's colors also defines its groups.
  local ok = pcall(function()
    require("snacks").picker.highlight.winhl("SnacksPicker")
  end)
  if not float or not ok then
    return ""
  end
  -- Through groups of our own: SnacksPicker links to NormalFloat, and mapping
  -- NormalFloat straight back to it paints nothing.
  local map = {}
  for group, snacks in pairs({ NormalFloat = "", FloatBorder = "Border", FloatTitle = "Title" }) do
    vim.api.nvim_set_hl(0, "WinterDash" .. group, { link = "SnacksPicker" .. snacks, default = true })
    map[#map + 1] = ("%s:WinterDash%s"):format(group, group)
  end
  table.sort(map)
  return table.concat(map, ",")
end

---The 'winhighlight' of the pane with the keyboard, and of the others.
---@param float boolean
---@return string lit
---@return string dim
function M.focus_colors(float)
  if not float then
    return "", "Normal:WinterDashInactive,NormalNC:WinterDashInactive"
  end
  local lit, dim = {}, {}
  for _, entry in ipairs(vim.split(M.pane_colors(true), ",", { trimempty = true })) do
    local group = entry:match("^(%a+):")
    if group ~= "FloatBorder" and group ~= "FloatTitle" then
      lit[#lit + 1] = entry
    end
    if group ~= "NormalFloat" then
      dim[#dim + 1] = entry
    end
  end
  vim.list_extend(lit, { "FloatBorder:WinterDashFocus", "FloatTitle:WinterDashFocus" })
  dim[#dim + 1] = "NormalFloat:WinterDashInactive"
  return table.concat(lit, ","), table.concat(dim, ",")
end

---Dim the editor behind the float, as pickers do. A transparent editor is left be:
--- there is no color to blend with.
---@return integer|nil win
local function open_backdrop()
  if not vim.o.termguicolors or not vim.api.nvim_get_hl(0, { name = "Normal", link = false }).bg then
    return nil
  end
  local win = vim.api.nvim_open_win(scratch("winter://backdrop", "winter_backdrop"), false, {
    relative = "editor",
    row = 0,
    col = 0,
    width = vim.o.columns,
    height = vim.o.lines,
    focusable = false,
    style = "minimal",
    zindex = 39,
  })
  vim.wo[win][0].winhighlight = "Normal:WinterDashBackdrop"
  vim.wo[win][0].winblend = 60
  return win
end

---Where the floating panes go now.
---@return winter.DashLayout
function View:layout()
  local size = self.maximized and { width = 1, height = 1 } or self.opts.size
  return layout.place(vim.o.columns, vim.o.lines - vim.o.cmdheight, size, {
    services_width = self.opts.services_width,
    beside_from = self.opts.beside_from,
    alone = self.services_hidden,
  })
end

---The title of a pane, if it has one.
---@param pane winter.DashPane
---@return string|nil
function View:title(pane)
  if pane == "prompt" then
    return " " .. self.opts.title .. " "
  elseif pane == "services" then
    return " Services "
  end
  return nil
end

---Open the panes, with the grid's buffer, and put the cursor in the grid.
---@param grid_buf integer
---@param opts winter.DashViewOpts
---@return winter.DashView
function M.open(grid_buf, opts)
  local self = setmetatable({
    opts = opts,
    float = opts.float,
    beside = vim.o.columns >= opts.beside_from,
    previous_tab = vim.api.nvim_get_current_tabpage(),
    previous_win = vim.api.nvim_get_current_win(),
    grid_buf = grid_buf,
    prompt_buf = scratch("winter://search", "winter_search"),
    services_buf = scratch("winter://services", "winter_services"),
    services_hidden = false,
    maximized = false,
  }, View)
  vim.bo[self.prompt_buf].buftype = "nofile"
  -- Completion menus have nothing to offer here.
  vim.b[self.prompt_buf].completion = false

  if self.float then
    local place = self:layout()
    self.beside = place.beside
    self.backdrop = open_backdrop()
    self.grid = vim.api.nvim_open_win(grid_buf, false, layout.float_config(place, "grid"))
    self.services =
      vim.api.nvim_open_win(self.services_buf, false, layout.float_config(place, "services", self:title("services")))
    self.prompt =
      vim.api.nvim_open_win(self.prompt_buf, true, layout.float_config(place, "prompt", self:title("prompt")))
  else
    vim.cmd(("tab sbuffer %d"):format(grid_buf))
    self.grid = vim.api.nvim_get_current_win()
    self.prompt = vim.api.nvim_open_win(self.prompt_buf, true, { split = "above", win = self.grid, height = 1 })
    vim.wo[self.prompt][0].winfixheight = true
    self.services = vim.api.nvim_open_win(self.services_buf, false, {
      split = self.beside and "right" or "below",
      win = self.grid,
      width = self.beside and opts.services_width or nil,
      height = not self.beside and math.max(3, math.floor(vim.o.lines / 3)) or nil,
    })
    vim.wo[self.services][0].winfixwidth = self.beside
    vim.api.nvim_win_set_height(self.prompt, 1)
  end
  local colors = M.pane_colors(self.float)
  set_options(self.grid, { sidescrolloff = 4, winhighlight = colors })
  set_options(self.prompt, { statuscolumn = "%#WinterDashPrompt# > ", winhighlight = colors })
  set_options(self.services, { winhighlight = colors })
  self.tab = vim.api.nvim_get_current_tabpage()
  -- A new window inherits a jump list, whose keys would bring other files in here.
  for _, pane in ipairs(PANES) do
    vim.api.nvim_win_call(self[pane], function()
      vim.cmd.clearjumps()
    end)
  end
  vim.api.nvim_set_current_win(self.grid)
  return self
end

---The buffers of the panes.
---@return integer[]
function View:buffers()
  return { self.grid_buf, self.prompt_buf, self.services_buf }
end

---The pane a window is, if it is one.
---@param win integer
---@return winter.DashPane|nil
function View:pane_of(win)
  for _, pane in ipairs(PANES) do
    if self[pane] == win then
      return pane
    end
  end
  return nil
end

---@return winter.DashPane|nil
function View:current()
  return self:pane_of(vim.api.nvim_get_current_win())
end

---@param pane winter.DashPane
function View:enter(pane)
  if vim.api.nvim_win_is_valid(self[pane]) then
    vim.api.nvim_set_current_win(self[pane])
  end
end

---Light up the border and title of the pane with the keyboard; darken the others.
function View:draw_focus()
  local current = vim.api.nvim_get_current_win()
  local lit, dim = M.focus_colors(self.float)
  for _, pane in ipairs(PANES) do
    if vim.api.nvim_win_is_valid(self[pane]) then
      vim.wo[self[pane]][0].winhighlight = self[pane] == current and lit or dim
    end
  end
end

---Put the floating panes where the screen and the toggles want them.
function View:place()
  if not self.float then
    return
  end
  local place = self:layout()
  self.beside = place.beside
  for _, pane in ipairs(PANES) do
    local config = layout.float_config(place, pane, self:title(pane))
    config.hide = pane == "services" and self.services_hidden or false
    vim.api.nvim_win_set_config(self[pane], config)
  end
  if self.backdrop and vim.api.nvim_win_is_valid(self.backdrop) then
    vim.api.nvim_win_set_config(
      self.backdrop,
      { relative = "editor", row = 0, col = 0, width = vim.o.columns, height = vim.o.lines }
    )
  end
end

---Hide or show the services, in a float.
---@return boolean changed
function View:toggle_services()
  if not self.float then
    return false
  end
  self.services_hidden = not self.services_hidden
  if self.services_hidden and self:current() == "services" then
    self:enter("grid")
  end
  self:place()
  return true
end

---Fill the editor, or go back to the configured size, in a float.
---@return boolean changed
function View:toggle_maximized()
  if not self.float then
    return false
  end
  self.maximized = not self.maximized
  self:place()
  return true
end

---The panes in the order <A-w> goes through them.
---@return winter.DashPane[]
function View:cycle_order()
  return self.services_hidden and { "prompt", "grid" } or { "prompt", "grid", "services" }
end

---Go to the next pane, around.
function View:cycle()
  local order, current = self:cycle_order(), self:current()
  for index, pane in ipairs(order) do
    if pane == current then
      return self:enter(order[index % #order + 1])
    end
  end
end

---Go to the pane in a direction. Floating panes only lead to each other: at an edge
--- nothing happens, rather than landing in a window behind.
---@param dir "h"|"j"|"k"|"l"
function View:go(dir)
  local services = self.beside and "l" or "j"
  local neighbours = {
    prompt = { j = "grid" },
    grid = { k = "prompt", [services] = "services" },
    services = self.beside and { h = "grid", k = "prompt" } or { k = "grid" },
  }
  local target = (neighbours[self:current() or ""] or {})[dir]
  if target and not (target == "services" and self.services_hidden) then
    self:enter(target)
  end
end

---Whether a window of this tab is an ordinary one, behind a float.
---@param win integer
---@return boolean
function View:is_behind(win)
  return self.float
    and vim.api.nvim_win_get_tabpage(win) == self.tab
    and vim.api.nvim_win_get_config(win).relative == ""
end

---Close the panes. A file that was opened in one of them stays: in its tab, or in
--- the window behind when they float.
---Hand a file opened in a pane to the window behind; when that window refuses another
--- buffer ('winfixbuf'), open it in a split beside it.
---@param buf integer
---@return integer win the window that shows it
function View:hand_over(buf)
  if pcall(vim.api.nvim_win_set_buf, self.previous_win, buf) then
    return self.previous_win
  end
  local split = self.previous_win
  pcall(vim.api.nvim_win_call, self.previous_win, function()
    vim.cmd.sbuffer(buf)
    split = vim.api.nvim_get_current_win()
  end)
  return split
end

---Leave the panes for the editor: the window behind, or the tab before.
---@param ours table<integer, integer> buffer by pane window
---@param foreign integer|nil a window showing something not ours
function View:leave(ours, foreign)
  local current = vim.api.nvim_get_current_win()
  if current == self.prompt then
    if vim.api.nvim_get_mode().mode:sub(1, 1) == "i" and vim.api.nvim_win_is_valid(self.previous_win) then
      -- Insert mode ends in the window behind, and would step its cursor left.
      local buf = vim.api.nvim_win_get_buf(self.previous_win)
      local cursor = vim.api.nvim_win_get_cursor(self.previous_win)
      vim.api.nvim_create_autocmd("InsertLeave", {
        once = true,
        callback = function()
          if vim.api.nvim_get_current_win() == self.previous_win and vim.api.nvim_get_current_buf() == buf then
            pcall(vim.api.nvim_win_set_cursor, 0, cursor)
          end
        end,
      })
    end
    vim.cmd.stopinsert()
  end
  if self.float then
    if vim.api.nvim_win_is_valid(self.previous_win) then
      local target = foreign and self:hand_over(vim.api.nvim_win_get_buf(foreign)) or self.previous_win
      if ours[vim.api.nvim_get_current_win()] then
        pcall(vim.api.nvim_set_current_win, target)
      end
    end
  elseif not foreign and vim.api.nvim_get_current_tabpage() == self.tab then
    if vim.api.nvim_tabpage_is_valid(self.previous_tab) then
      vim.api.nvim_set_current_tabpage(self.previous_tab)
    end
  end
end

---Close the panes and the backdrop. A file opened in a pane moves to the window
--- behind. The panes close even when leaving them fails.
function View:close()
  local ours = { [self.grid] = self.grid_buf, [self.prompt] = self.prompt_buf, [self.services] = self.services_buf }
  local foreign = nil
  for _, win in ipairs(vim.api.nvim_tabpage_is_valid(self.tab) and vim.api.nvim_tabpage_list_wins(self.tab) or {}) do
    local taken = ours[win] and ours[win] ~= vim.api.nvim_win_get_buf(win)
    if taken or (not self.float and not ours[win] and vim.api.nvim_win_get_config(win).relative == "") then
      foreign = win
    end
  end
  local left, err = pcall(self.leave, self, ours, foreign)
  if self.backdrop and vim.api.nvim_win_is_valid(self.backdrop) then
    vim.api.nvim_win_close(self.backdrop, true)
  end
  for win, buf in pairs(ours) do
    if vim.api.nvim_win_is_valid(win) and (self.float or vim.api.nvim_win_get_buf(win) == buf) then
      if not pcall(vim.api.nvim_win_close, win, true) then
        -- The last window of the editor cannot be closed.
        vim.api.nvim_win_set_buf(win, vim.api.nvim_create_buf(true, false))
      end
    end
  end
  if not left then
    vim.notify("winter.dashboard: " .. tostring(err), vim.log.levels.WARN)
  end
end

return M
