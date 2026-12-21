-- What the dashboard tells listeners, and how it reports trouble.

local expect = MiniTest.expect
local T = MiniTest.new_set()

local board = require("support.board")
local feed = board.feed

---Record the data of User events while `fn` runs.
local function heard(patterns, fn)
  local got = {}
  local group = vim.api.nvim_create_augroup("test_dashboard_events", { clear = true })
  for _, pattern in ipairs(patterns) do
    got[pattern] = {}
    vim.api.nvim_create_autocmd("User", {
      group = group,
      pattern = pattern,
      callback = function(event)
        table.insert(got[pattern], event.data)
      end,
    })
  end
  local ok, err = pcall(fn)
  vim.api.nvim_del_augroup_by_id(group)
  if not ok then
    error(err, 0)
  end
  return got
end

T["opening and reading the status are announced with the buffer"] = function()
  local buf
  local got = heard({ "WinterDashboardOpened", "WinterDashboardRefreshed" }, function()
    board.with("float", function(dashboard)
      buf = vim.fn.bufnr("winter://dashboard")
      dashboard.refresh()
    end)
  end)
  expect.equality(got.WinterDashboardOpened, { { buf = buf } })
  expect.equality(#got.WinterDashboardRefreshed >= 2, true)
  expect.equality(got.WinterDashboardRefreshed[1], { buf = buf })
end

T["the status is read again when coming back from outside, not between panes"] = function()
  local closed_reads
  board.with("float", function(dashboard, deps)
    local function reads()
      return #vim.tbl_filter(function(argv)
        return table.concat(argv, " "):find("workspace status", 1, true) ~= nil
      end, deps.runner.calls)
    end
    local opened = reads()
    feed("<A-w>")
    feed("<A-w>")
    feed("<A-w>")
    expect.equality(reads(), opened)
    vim.cmd("tabnew")
    vim.cmd("tabclose")
    expect.equality(vim.bo.filetype, "winter_dashboard")
    expect.equality(reads(), opened + 1)
    dashboard.close()
    dashboard.refresh()
    closed_reads = reads() - opened - 1
  end)
  expect.equality(closed_reads, 0)
end

T["a change of selection is announced; a move past the edge is not"] = function()
  local got
  board.with("float", function()
    feed("/alphaapi<CR>")
    got = heard({ "WinterDashboardSelectionChanged" }, function()
      feed("l")
      feed("l")
    end).WinterDashboardSelectionChanged
  end)
  expect.equality(#got, 1)
  expect.equality(got[1].selection, {
    kind = "worktree",
    env = "beta",
    repo = "api",
    label = "beta/api",
    path = board.ROOT .. "/beta/api",
  })
end

T["a status that answers after the close is dropped, and one that never answers holds up only its opening"] = function()
  local pending = {}
  local opts = {
    root = "/fake/slow",
    routes = {
      {
        "workspace status",
        function(_, reply)
          pending[#pending + 1] = reply
        end,
      },
    },
  }
  local heard_late = heard({ "WinterDashboardRefreshed" }, function()
    board.with("float", function() end, opts)
    pending[1](require("support.fakes").prints(require("support.fixtures").board_status))
  end).WinterDashboardRefreshed
  expect.equality(heard_late, {})
  -- The next opening reads again, though an earlier read is still on its way.
  board.with("float", function(dashboard)
    expect.equality(#pending, 2)
    dashboard.refresh()
    expect.equality(#pending, 2)
  end, opts)
end

T["the selection is nil before the first status, and for another buffer"] = function()
  local dashboard = require("winter.dashboard")
  board.with("float", function()
    expect.equality(dashboard.get_selection(99999), nil)
    expect.equality(dashboard.get_selection(vim.fn.bufnr("winter://dashboard")) ~= nil, true)
  end)
  board.with("float", function()
    expect.equality(dashboard.get_selection(), nil)
  end, { root = "/fake/unread", routes = { { "workspace status", function() end } } })
end

T["trouble reading the status, or no workspace, is reported"] = function()
  local notes = {}
  board.stubbed(vim, "notify", function(message, level)
    notes[#notes + 1] = { message, level }
  end, function()
    board.with("float", function() end, {
      root = "/fake/broken",
      routes = { { "workspace status", { code = 2, stderr = "config is broken" } } },
    })
    local deps = board.deps()
    deps.find_root = function() end
    require("winter.dashboard").open(deps)
  end)
  expect.equality(notes[1], { "winter.dashboard: config is broken", vim.log.levels.ERROR })
  expect.equality(notes[2], { "winter.nvim: not inside a winter workspace", vim.log.levels.WARN })
  expect.equality(require("winter.dashboard").is_open(), false)
end

return T
