-- The dashboard's keys: actions, their configuration, help, and keeping global
-- mappings out.

local expect = MiniTest.expect
local T = MiniTest.new_set()

local board = require("support.board")
local feed, pane_after = board.feed, board.pane_after

---Go to a cell of the grid by searching for it.
local function go(query)
  feed("/" .. query .. "<CR>")
end

T["diff keys diff the repo or its environment, against main, master or the previous commit"] = function()
  board.with("float", function(dashboard, deps)
    go("betaapi")
    for _, key in ipairs({ "d", "D", "a", "A", "s", "S", "e", "E" }) do
      feed(key)
    end
    local got = vim.tbl_map(function(call)
      return { call[1].repo or "env", call[1].mode, call[1].base or "main" }
    end, deps.calls.diff)
    expect.equality(got, {
      { "api", "uncommitted", "main" },
      { "env", "uncommitted", "main" },
      { "api", "branch", "main" },
      { "env", "branch", "main" },
      { "api", "branch", "origin/master" },
      { "env", "branch", "origin/master" },
      { "api", "branch", "HEAD~1" },
      { "env", "branch", "HEAD~1" },
    })
    -- The status on screen goes along, so that the diff need not read it again.
    expect.equality(deps.calls.diff[1][1].env, "beta")
    expect.equality(deps.calls.diff[1][1].root, board.ROOT)
    expect.equality(deps.calls.diff[1][1].status.environments[2].name, "beta")
    -- A standalone has no environment and no main branch in the status: its own
    -- checkout is diffed against the branch it tracks.
    go("canon")
    feed("d")
    -- A source checkout is diffed against the main branch its worktrees report.
    go("api")
    feed("a")
    expect.equality(deps.calls.diff_checkout, {
      { board.ROOT .. "/canon", "canon", "uncommitted", "@{upstream}" },
      { board.ROOT .. "/projects/api", "projects/api", "branch", "origin/main" },
    })
    expect.equality(dashboard.is_open(), true)
  end, { config = { diff = { mode = "uncommitted" } } })
end

T["o opens the selection, after closing the dashboard"] = function()
  board.with("float", function(dashboard, deps)
    go("alphaweb")
    feed("o")
    expect.equality(deps.calls.switch_to, { { board.ROOT .. "/alpha/web", "alpha/web", board.ROOT } })
    expect.equality(dashboard.is_open(), false)
    expect.equality(board.win("dashboard"), -1)
  end)
end

T["files, grep and log open pickers in the selection"] = function()
  for _, case in ipairs({
    { "f", "files", { cwd = board.ROOT .. "/beta/web", title = "beta/web" } },
    { "gr", "grep", { cwd = board.ROOT .. "/beta/web", title = "beta/web" } },
    { "gl", "git_log", { cwd = board.ROOT .. "/beta/web", title = "beta/web" } },
  }) do
    board.with("float", function(dashboard, deps)
      go("betaweb")
      feed(case[1])
      expect.equality(deps.calls.pick, { { case[2], case[3] } })
      expect.equality(dashboard.is_open(), false)
    end)
  end
  -- An environment is searched through its worktrees.
  board.with("float", function(_, deps)
    go("beta")
    feed("f")
    expect.equality(deps.calls.pick[1][2].dirs, { board.ROOT .. "/beta/api", board.ROOT .. "/beta/web" })
  end)
end

T["T opens winter's own dashboard, and quitting it comes back"] = function()
  board.with("float", function(dashboard, deps)
    feed("T")
    expect.equality(dashboard.is_open(), false)
    expect.equality(#deps.calls.tui, 1)
    deps.calls.tui[1][1]()
    expect.equality(dashboard.is_open(), true)
  end)
end

T["dashboard.keys overrides, adds and removes keys"] = function()
  local got
  board.with("float", function(dashboard)
    go("betaweb")
    expect.equality(vim.fn.maparg("d", "n", false, true).desc, "Winter: refresh")
    expect.equality(vim.fn.maparg("T", "n"), "")
    feed("x")
    expect.equality({ got.label, got.path, got.kind }, { "beta/web", board.ROOT .. "/beta/web", "worktree" })
    expect.equality(dashboard.is_open(), false)
  end, {
    config = {
      dashboard = {
        keys = {
          d = "refresh",
          T = false,
          x = function(sel, ctx)
            got = sel
            ctx.close()
          end,
        },
      },
    },
  })
  -- The buffer is kept; a later use without those keys has the defaults again.
  board.with("float", function()
    expect.equality(vim.fn.maparg("T", "n") ~= "", true)
    expect.equality(vim.fn.maparg("x", "n"), "")
  end)
end

T["an unknown action is reported, not mapped"] = function()
  local notes = {}
  board.stubbed(vim, "notify", function(message)
    notes[#notes + 1] = message
  end, function()
    board.with("float", function()
      expect.equality(vim.fn.maparg("x", "n"), "")
    end, { config = { dashboard = { keys = { x = "fly" } } } })
  end)
  expect.equality(vim.tbl_contains(notes, 'winter.nvim: unknown dashboard action "fly"'), true)
end

T["quick <A-w> presses do not reach a longer global mapping"] = function()
  local reached = false
  vim.keymap.set("n", "<A-w><A-w>", function()
    reached = true
  end)
  board.with("float", function()
    expect.equality(pane_after("<A-w><A-w>"), "winter_search")
    expect.equality(reached, false)
  end)
  vim.keymap.del("n", "<A-w><A-w>")
end

T["keys that start a longer global mapping come first, so they do not wait"] = function()
  vim.keymap.set("n", "<A-w><A-w>", "<Nop>")
  vim.keymap.set("n", "dx", "<Nop>")
  board.with("float", function()
    for _, name in ipairs({ "search", "dashboard", "services" }) do
      local at = {}
      for index, keymap in ipairs(vim.api.nvim_buf_get_keymap(vim.fn.bufnr("winter://" .. name), "n")) do
        at[keymap.lhs] = { index = index, nowait = keymap.nowait }
      end
      expect.equality(at["<M-w>"].nowait, 1)
      expect.equality(at["<M-w>"].index < at["<M-w><M-w>"].index, true)
      if name == "dashboard" then
        expect.equality(at.d.index < at.dx.index, true)
      end
    end
  end)
  vim.keymap.del("n", "<A-w><A-w>")
  vim.keymap.del("n", "dx")
end

T["global mappings stay out of the dashboard, except winter's own"] = function()
  local hits = {}
  local function global(lhs, desc)
    vim.keymap.set("n", lhs, function()
      hits[#hits + 1] = lhs
    end, { desc = desc })
  end
  global("K")
  global("ZQ")
  global("Q", "Winter something")
  vim.keymap.set("n", "<F7>", "G", { remap = true })
  board.with("float", function(dashboard)
    for _, pane in ipairs({ "", "<A-w>", "<A-w>" }) do
      feed(pane)
      feed("K")
      feed("ZQ")
    end
    expect.equality(hits, {})
    expect.equality(vim.bo.filetype, "winter_search")
    feed("Q")
    expect.equality(hits, { "Q" })
    feed("<C-w>j")
    feed("gg")
    local top = dashboard.get_selection().label
    feed("<F7>")
    expect.equality(dashboard.get_selection().label ~= top, true)
  end)
  for _, lhs in ipairs({ "K", "ZQ", "Q", "<F7>" }) do
    vim.keymap.del("n", lhs)
  end
end

T["? lists the keys of the pane, and goes with it"] = function()
  local function help_shown()
    for _, window in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local title = vim.api.nvim_win_get_config(window).title
      if title and title[1][1] == " Keys " then
        return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(window), 0, -1, false), "\n")
      end
    end
  end
  board.with("float", function()
    feed("?")
    expect.equality(help_shown():find("diff env main", 1, true) ~= nil, true)
    feed("?")
    expect.equality(help_shown(), nil)
    feed("?")
    feed("<C-w>k")
    expect.equality(help_shown(), nil)
    -- From the search box, while typing, as each kind of terminal sends Ctrl-/.
    feed("i<C-S-/>")
    expect.equality(help_shown():find("go to the next pane", 1, true) ~= nil, true)
    for _, key in ipairs({ "<C-S-/>", "<C-/>", "<C-/>", "<C-_>", "<C-_>" }) do
      local shown = help_shown() ~= nil
      feed("i" .. key)
      expect.equality({ key, help_shown() ~= nil }, { key, not shown })
    end
    -- Ctrl-? as Neovide sends it, which is not the DEL of a terminal's Backspace.
    local shown = help_shown() ~= nil
    vim.api.nvim_feedkeys("i\128\252\004?", "mx", false)
    expect.equality(help_shown() ~= nil, not shown)
  end)
end

T[":WinterDashboardDiff diffs the selection, with the status on screen"] = function()
  board.with("float", function(_, deps)
    go("betaapi")
    vim.cmd("WinterDashboardDiff env staged")
    vim.cmd("WinterDashboardDiff")
    local asked = vim.tbl_map(function(call)
      return { call[1].env, call[1].repo or "env", call[1].mode, call[1].root, call[1].status ~= nil }
    end, deps.calls.diff)
    expect.equality(asked, {
      { "beta", "env", "staged", board.ROOT, true },
      { "beta", "api", "branch", board.ROOT, true },
    })
  end)
end

return T
