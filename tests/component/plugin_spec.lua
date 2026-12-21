-- The commands, the public API, and how the composition root wires the features.

local expect = MiniTest.expect
local T = MiniTest.new_set()

local board = require("support.board")

local plugin = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h") .. "/plugin/winter.lua"
vim.g.loaded_winter = nil
vim.cmd.source(plugin)

T["the commands are defined, and :Winter completes its subcommands"] = function()
  local commands = vim.api.nvim_get_commands({})
  for _, name in ipairs({
    "Winter",
    "WinterWorktrees",
    "WinterWorkspaces",
    "WinterDiff",
    "WinterDashboard",
    "WinterRefresh",
  }) do
    expect.equality({ name, type(commands[name]) }, { name, "table" })
  end
  expect.equality(vim.fn.getcompletion("Winter ref", "cmdline"), { "refresh" })
end

T[":WinterDiff reads an environment, --repo and global winter args"] = function()
  local asked = {}
  board.stubbed(require("winter"), "diff", function(opts)
    asked[#asked + 1] = opts
  end, function()
    vim.cmd("WinterDiff! beta --repo api --winter=/x")
    vim.cmd("Winter diff gamma")
  end)
  expect.equality(asked, {
    { env = "beta", repo = "api", winter_args = { "--winter=/x" }, mode = "uncommitted" },
    { env = "gamma" },
  })
end

T[":WinterRefresh says so when the dashboard is not open"] = function()
  local notes = {}
  board.stubbed(vim, "notify", function(message)
    notes[#notes + 1] = message
  end, function()
    vim.cmd("WinterRefresh")
  end)
  expect.equality(notes, { "winter.nvim: dashboard is not open" })
end

T["the clients are built from the config, or the args of one use"] = function()
  local winter = require("winter")
  winter.setup({ winter_cmd = "w", winter_args = { "--winter=/src" } })
  local ok, err = pcall(function()
    local deps = winter.dashboard_deps()
    expect.equality(deps.cli:argv("status"), { "w", "--winter=/src", "ws", "status", "--json" })
    expect.equality(deps.config, winter.config)
    local once = winter.dashboard_deps({ winter_args = { "--verbose" } })
    expect.equality(once.cli:argv("status"), { "w", "--verbose", "workspace", "status", "--json" })
  end)
  winter.setup()
  if not ok then
    error(err, 0)
  end
end

T["switching from the dashboard pins its workspace"] = function()
  local winter = require("winter")
  local switched, pinned
  board.stubbed(require("winter.core.session"), "switch_to", function(path, label, opts)
    switched = { path, label, opts.cd_command }
  end, function()
    board.stubbed(require("winter.core.workspace"), "pin", function(root)
      pinned = root
    end, function()
      winter.switch_to("/ws/beta/api", "beta/api", "/ws")
    end)
  end)
  expect.equality(switched, { "/ws/beta/api", "beta/api", "cd" })
  expect.equality(pinned, "/ws")
end

T["dashboard_diff diffs the dashboard's selection, and says so when it is closed"] = function()
  local winter = require("winter")
  local asked
  board.with("float", function(_, deps)
    board.feed("/betaapi<CR>")
    winter.dashboard_diff({ mode = "staged" })
    asked = deps.calls.diff[1][1]
  end)
  expect.equality({ asked.env, asked.repo, asked.mode, asked.root }, { "beta", "api", "staged", board.ROOT })
  local notes = {}
  board.stubbed(vim, "notify", function(message)
    notes[#notes + 1] = message
  end, function()
    winter.dashboard_diff()
  end)
  expect.equality(notes, { "winter.nvim: nothing selected in an open dashboard" })
end

T["the pickers say so outside a workspace"] = function()
  local notes = {}
  board.stubbed(require("winter.core.workspace"), "find_root_from_context", function() end, function()
    board.stubbed(vim, "notify", function(message)
      notes[#notes + 1] = message
    end, function()
      require("winter").worktrees()
      require("winter").open()
    end)
  end)
  expect.equality(notes, { "winter.nvim: not inside a winter workspace", "winter.nvim: not inside a winter workspace" })
end

T["winter's own dashboard keeps the keyboard in its float"] = function()
  local back = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(false, true)
  local float = vim.api.nvim_open_win(buf, true, { relative = "editor", row = 1, col = 1, width = 10, height = 3 })
  local group = vim.api.nvim_create_augroup("test_trap_focus", { clear = true })
  require("winter.tui").trap_focus(float, group)
  vim.api.nvim_set_current_win(back)
  vim.wait(200, function()
    return vim.api.nvim_get_current_win() == float
  end, 5)
  local held = vim.api.nvim_get_current_win() == float
  vim.api.nvim_win_close(float, true)
  vim.api.nvim_del_augroup_by_id(group)
  expect.equality(held, true)
end

return T
