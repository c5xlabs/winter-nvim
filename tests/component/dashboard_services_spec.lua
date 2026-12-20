-- The services pane: its own selection, and starting and stopping services.

local expect = MiniTest.expect
local T = MiniTest.new_set()

local board = require("support.board")
local fakes = require("support.fakes")
local fixtures = require("support.fixtures")
local feed = board.feed

---The selected line of the services pane, and its group.
local function selected()
  local buf = vim.fn.bufnr("winter://services")
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
    if mark[4].hl_group and mark[4].hl_group:find("^WinterDashSelection") then
      return vim.trim(vim.api.nvim_buf_get_lines(buf, mark[2], mark[2] + 1, false)[1]), mark[4].hl_group
    end
  end
end

T["the services pane selects a scope or a service, and acts on it"] = function()
  local acted, notes = {}, {}
  local routes = {
    { "service status", fakes.prints(fixtures.services) },
    {
      "workspace service",
      function(argv)
        acted[#acted + 1] = argv[#argv - 1] .. " " .. argv[#argv]
        return argv[#argv - 1] == "down" and { code = 1, stderr = "refused" } or { code = 0 }
      end,
    },
  }
  board.stubbed(vim, "notify", function(message)
    notes[#notes + 1] = message
  end, function()
    board.with("float", function()
      feed("/alphaapi<CR>")
      -- It starts on the environment selected in the grid, dimmed while elsewhere.
      local line, group = selected()
      expect.equality({ line:find("Alpha") ~= nil, group }, { true, "WinterDashSelectionInactive" })
      feed("<A-w>")
      expect.equality(vim.bo.filetype, "winter_services")
      expect.equality(select(2, selected()), "WinterDashSelection")
      feed("u")
      feed("j")
      expect.equality(selected():find("^api") ~= nil, true)
      feed("r")
      feed("j")
      feed("d")
      feed("gg")
      feed("R")
      feed("G")
      expect.equality(selected():find("^web") ~= nil, true)
    end, { routes = routes })
  end)
  expect.equality(acted, { "up alpha", "restart alpha/api", "down alpha/web", "restart workspace" })
  expect.equality(vim.tbl_contains(notes, "Stopping alpha/web failed: refused"), true)
  expect.equality(vim.tbl_contains(notes, "Restarted alpha/api"), true)
end

T["the services badge each environment in the grid"] = function()
  board.with("float", function()
    local grid = vim.api.nvim_buf_get_lines(vim.fn.bufnr("winter://dashboard"), 0, -1, false)
    expect.equality(table.concat(grid, "\n"):find("◐ Alpha", 1, true) ~= nil, true)
  end, { routes = { { "service status", fakes.prints(fixtures.services) } } })
end

T["service_keys change the keys of the services pane"] = function()
  local acted = {}
  board.with("float", function()
    feed("<A-w>")
    feed("x")
    expect.equality(vim.fn.maparg("u", "n"), "")
  end, {
    config = { dashboard = { service_keys = { u = false, x = "service_down" } } },
    routes = {
      { "service status", fakes.prints(fixtures.services) },
      {
        "workspace service",
        function(argv)
          acted[#acted + 1] = argv[#argv - 1]
          return { code = 0 }
        end,
      },
    },
  })
  expect.equality(acted, { "down" })
end

return T
