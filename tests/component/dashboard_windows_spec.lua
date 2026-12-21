-- The dashboard's windows: how they open, light up, move focus and close.

local expect = MiniTest.expect
local T = MiniTest.new_set()

local board = require("support.board")
local feed, pane_after, win = board.feed, board.pane_after, board.win

local PANES = { "search", "dashboard", "services" }

T["it opens on the grid, in a buffer that is kept between uses"] = function()
  local first
  board.with("float", function(dashboard)
    expect.equality({ vim.bo.filetype, vim.api.nvim_get_mode().mode }, { "winter_dashboard", "n" })
    first = vim.api.nvim_get_current_buf()
    expect.equality(
      { vim.bo.buftype, vim.bo.modifiable, vim.bo.bufhidden },
      { "nofile", false, "hide" }
    )
    expect.equality(dashboard.is_open(), true)
  end)
  board.with("float", function()
    expect.equality(vim.api.nvim_get_current_buf(), first)
  end)
  expect.equality(require("winter.dashboard").is_open(), false)
end

T["opening it again from the front closes it"] = function()
  board.with("float", function(dashboard, deps)
    dashboard.open(deps)
    expect.equality(dashboard.is_open(), false)
    expect.equality(win("dashboard"), -1)
  end)
end

T["in a tab it opens ordinary windows, which close together"] = function()
  board.with("tab", function(dashboard, _, home)
    local tab = vim.api.nvim_get_current_tabpage()
    expect.equality(tab ~= home, true)
    local wins = vim.api.nvim_tabpage_list_wins(tab)
    expect.equality(#wins, 3)
    for _, window in ipairs(wins) do
      expect.equality(vim.api.nvim_win_get_config(window).relative, "")
    end
    vim.cmd("quit")
    vim.wait(500, function()
      return not dashboard.is_open()
    end, 5)
    expect.equality(vim.api.nvim_tabpage_is_valid(tab), false)
    expect.equality(vim.api.nvim_get_current_tabpage(), home)
  end)
end

T["a file opened in a window of the tab replaces the dashboard"] = function()
  board.with("tab", function(dashboard)
    local tab = vim.api.nvim_get_current_tabpage()
    vim.cmd("edit opened-from-dashboard.txt")
    vim.wait(500, function()
      return not dashboard.is_open()
    end, 5)
    expect.equality(#vim.api.nvim_tabpage_list_wins(tab), 1)
    expect.equality(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "opened-from-dashboard.txt")
    vim.cmd("tabclose")
  end)
end

T["a file opened in a floating pane goes to the window behind"] = function()
  local behind = vim.api.nvim_get_current_win()
  local before = vim.api.nvim_win_get_buf(behind)
  board.with("float", function(dashboard)
    vim.cmd("edit opened-from-float.txt")
    vim.wait(500, function()
      return not dashboard.is_open()
    end, 5)
    expect.equality(vim.api.nvim_get_current_win(), behind)
    expect.equality(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "opened-from-float.txt")
  end)
  vim.api.nvim_win_set_buf(behind, before)
end

T["a file opened in a pane, behind which no buffer may change, goes to a split"] = function()
  local behind = vim.api.nvim_get_current_win()
  local floats = function()
    return #vim.tbl_filter(function(window)
      return vim.api.nvim_win_get_config(window).relative ~= ""
    end, vim.api.nvim_list_wins())
  end
  vim.wo[behind].winfixbuf = true
  local ok, err = pcall(board.with, "float", function(dashboard)
    vim.cmd("edit opened-beside.txt")
    vim.wait(500, function()
      return not dashboard.is_open()
    end, 5)
    expect.equality(floats(), 0)
    expect.equality(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "opened-beside.txt")
    expect.equality(vim.api.nvim_get_current_win() ~= behind, true)
  end)
  for _, window in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if window ~= behind then
      vim.api.nvim_win_close(window, true)
    end
  end
  vim.wo[behind].winfixbuf = false
  if not ok then
    error(err, 0)
  end
end

T["entering a window behind closes the float; another tab does not"] = function()
  local behind = vim.api.nvim_get_current_win()
  board.with("float", function(dashboard)
    vim.cmd("tabnew")
    vim.wait(50)
    vim.cmd("tabclose")
    vim.wait(50)
    expect.equality(dashboard.is_open(), true)
    expect.equality(vim.bo.filetype, "winter_dashboard")
    vim.api.nvim_set_current_win(behind)
    vim.wait(500, function()
      return not dashboard.is_open()
    end, 5)
    expect.equality(vim.api.nvim_get_current_win(), behind)
    expect.equality(win("dashboard"), -1)
  end)
end

T["escape closes it from every pane in normal mode"] = function()
  for _, way in ipairs({ "", "i<Esc>", "<A-w><A-w>" }) do
    board.with("float", function(dashboard)
      feed(way)
      expect.equality(dashboard.is_open(), true)
      feed("<Esc>")
      expect.equality({ way, dashboard.is_open() }, { way, false })
    end)
  end
end

T["floating panes lead only to each other"] = function()
  board.sized(200, 50, function()
    board.with("float", function()
      expect.equality(pane_after("<C-w>k"), "winter_search")
      expect.equality(pane_after("<C-w>k"), "winter_search")
      expect.equality(pane_after("<C-w>j"), "winter_dashboard")
      expect.equality(pane_after("<C-w>j"), "winter_dashboard")
      expect.equality(pane_after("<C-w>l"), "winter_services")
      expect.equality(pane_after("<C-w>l"), "winter_services")
      expect.equality(pane_after("<C-w>h"), "winter_dashboard")
      expect.equality(pane_after("<C-w>w"), "winter_services")
      expect.equality(pane_after("<A-w>"), "winter_search")
    end)
  end)
end

T["only the pane with the keyboard is lit, and no other plugin's colors leak in"] = function()
  local global = vim.go.winhighlight
  vim.go.winhighlight = "Normal:SomeTree,NormalFloat:SomeTree"
  board.sized(200, 50, function()
    for _, position in ipairs({ "float", "tab" }) do
      board.with(position, function()
        local function lit()
          return vim.tbl_filter(function(name)
            local colors = vim.wo[win(name)].winhighlight
            expect.equality(colors:find("SomeTree"), nil)
            return not colors:find("WinterDashInactive")
          end, PANES)
        end
        expect.equality(lit(), { "dashboard" })
        feed("<A-w>")
        expect.equality(lit(), { "services" })
        feed("<A-w>")
        expect.equality(lit(), { "search" })
      end)
    end
  end)
  vim.go.winhighlight = global
end

T["the selection is painted over its row, and the grid hides the cursor"] = function()
  local guicursor = vim.o.guicursor
  board.with("float", function(dashboard)
    -- The selection is kept between uses: start from a worktree.
    feed("/alphaapi<CR>")
    local buf = vim.api.nvim_get_current_buf()
    expect.equality(vim.o.guicursor:find("WinterDashCursor") ~= nil, true)
    local priorities = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
      expect.equality(mark[4].line_hl_group, nil)
      priorities[mark[4].hl_group or ""] = mark[4].priority
    end
    expect.equality(priorities.WinterDashSelection > priorities.WinterDashRow, true)
    feed("i<Esc>")
    expect.equality(vim.o.guicursor, guicursor)
    -- Only a standalone is selected along its whole row.
    feed("<C-w>j")
    for _, cell in ipairs(dashboard.get_cells()) do
      vim.api.nvim_win_set_cursor(0, { cell.row + 1, cell.col_start })
      vim.api.nvim_exec_autocmds("CursorMoved", { buffer = buf })
      local whole = false
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
        whole = whole or (mark[4].hl_eol and mark[4].hl_group == "WinterDashSelection") or false
      end
      expect.equality({ cell.kind, whole }, { cell.kind, cell.kind == "standalone" })
    end
  end)
  expect.equality(vim.o.guicursor, guicursor)
end

T["the services can be hidden, and the dashboard maximized"] = function()
  board.sized(200, 50, function()
    board.with("float", function(dashboard)
      local grid, services = win("dashboard"), win("services")
      local width = vim.api.nvim_win_get_width(grid)
      feed("<A-w>")
      feed("<A-p>")
      expect.equality(vim.api.nvim_win_get_config(services).hide, true)
      expect.equality(vim.api.nvim_win_get_width(grid) > width, true)
      expect.equality(vim.bo.filetype, "winter_dashboard")
      expect.equality(pane_after("<A-w>"), "winter_search")
      feed("<C-w>j<A-p>")
      expect.equality(vim.api.nvim_win_get_config(services).hide, false)
      expect.equality(vim.api.nvim_win_get_width(grid), width)
      feed("<A-m>")
      expect.equality(vim.api.nvim_win_get_width(grid) > width, true)
      feed("<A-m>")
      expect.equality(vim.api.nvim_win_get_width(grid), width)
      expect.equality(dashboard.is_open(), true)
    end)
  end)
end

T["the services pane's width and where it goes beside are configured"] = function()
  board.sized(200, 50, function()
    board.with("float", function()
      expect.equality(vim.api.nvim_win_get_width(win("services")), 30)
    end, { config = { dashboard = { services = { width = 30 } } } })
    board.with("float", function()
      local grid, services = win("dashboard"), win("services")
      expect.equality(vim.api.nvim_win_get_width(services), vim.api.nvim_win_get_width(grid))
    end, { config = { dashboard = { services = { beside_from = 500 } } } })
  end)
end

return T
