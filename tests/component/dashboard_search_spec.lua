-- Finding cells: the search box, its matches and its history.

local expect = MiniTest.expect
local T = MiniTest.new_set()

local board = require("support.board")
local fakes = require("support.fakes")
local fixtures = require("support.fixtures")
local feed, pane_after = board.feed, board.pane_after

local function selected(dashboard)
  return dashboard.get_selection().label
end

T["/ starts a new search, and i carries on with the last one"] = function()
  board.with("float", function(dashboard)
    feed("/betaweb")
    expect.equality(vim.bo.filetype, "winter_search")
    expect.equality(selected(dashboard), "beta/web")
    feed("<C-w>j")
    feed("/alpha")
    expect.equality(vim.api.nvim_get_current_line(), "alpha")
    feed("<C-w>j")
    feed("iweb")
    expect.equality(vim.api.nvim_get_current_line(), "alphaweb")
  end)
end

T["<CR> in the box goes to the grid, on the best match if there is one"] = function()
  board.with("float", function(dashboard)
    feed("/betaapi<CR>")
    expect.equality({ vim.bo.filetype, selected(dashboard) }, { "winter_dashboard", "beta/api" })
    feed("/asoidfjioasdf<CR>")
    expect.equality({ vim.bo.filetype, selected(dashboard) }, { "winter_dashboard", "beta/api" })
  end)
end

T["<CR> settles on a match first, and opens it the second time"] = function()
  board.with("float", function(dashboard, deps)
    feed("/betaapi<CR>")
    expect.equality(deps.calls.switch_to, nil)
    feed("<CR>")
    expect.equality(deps.calls.switch_to, { { board.ROOT .. "/beta/api", "beta/api", board.ROOT } })
    expect.equality(dashboard.is_open(), false)
  end)
end

T["moving off a match stays put when the status is read again"] = function()
  board.with("float", function(dashboard)
    feed("/betaweb<CR>")
    feed("k")
    local moved = selected(dashboard)
    expect.equality(moved ~= "beta/web", true)
    dashboard.refresh()
    expect.equality(selected(dashboard), moved)
  end)
end

T["a search typed before the status arrives takes effect when it does"] = function()
  local deliver
  board.with("float", function(dashboard)
    feed("/betaweb")
    expect.equality(dashboard.get_selection(), nil)
    deliver(fakes.prints(fixtures.board_status))
    expect.equality(selected(dashboard), "beta/web")
  end, {
    routes = {
      {
        "workspace status",
        function(_, reply)
          deliver = reply
        end,
      },
    },
    -- Another workspace, so that no status of an earlier spec is on screen.
    root = "/fake/early",
  })
end

T["matches are stepped through in reading order, from the best one"] = function()
  board.with("float", function(dashboard)
    local function after(keys)
      feed(keys)
      return selected(dashboard)
    end
    expect.equality(after("/api"), "projects/api")
    expect.equality(after("<Tab>"), "alpha/api")
    expect.equality(after("<Tab>"), "beta/api")
    expect.equality(after("<Tab>"), "projects/api")
    expect.equality(after("<S-Tab>"), "beta/api")
    expect.equality(after("<Down>"), "projects/api")
    expect.equality(after("<Up>"), "beta/api")
    feed("<C-w>j")
    expect.equality(after("n"), "projects/api")
    expect.equality(after("N"), "beta/api")
  end)
end

T["without a search, <Tab> steps through rows"] = function()
  board.with("float", function(dashboard)
    feed("/alphaapi<CR>")
    feed("/")
    expect.equality(vim.api.nvim_get_current_line(), "")
    feed("<Tab>")
    expect.equality(selected(dashboard), "alpha/web")
    feed("<S-Tab>")
    expect.equality(selected(dashboard), "alpha/api")
  end)
end

T["while typing, Ctrl and hjkl move the selection, from the newest match"] = function()
  board.with("float", function(dashboard)
    feed("/alphaapi")
    for _, way in ipairs({
      { "<C-l>", "beta/api" },
      { "<C-j>", "beta/web" },
      { "<C-h>", "alpha/web" },
      { "<C-k>", "alpha/api" },
    }) do
      feed(way[1])
      expect.equality(selected(dashboard), way[2])
    end
    -- A key pressed right after typing acts on the new match.
    feed("ccbetaapi<C-j>")
    expect.equality(selected(dashboard), "beta/web")
  end)
end

T["picker keys move by half pages and to the ends, from the box too"] = function()
  board.with("float", function(dashboard)
    local function after(keys)
      feed(keys)
      return selected(dashboard)
    end
    after("/alphaapi<Esc>")
    expect.equality(after("<C-e>"), "alpha/web")
    expect.equality(after("i<C-y>"), "alpha/api")
    expect.equality(after("G"), "alpha/web")
    local top = after("gg")
    expect.equality(top ~= "alpha/web", true)
    after("G")
    expect.equality(after("1G"), top)
    expect.equality(after("<C-d>") ~= top, true)
    expect.equality(after("<C-u>"), top)
    expect.equality(vim.bo.filetype, "winter_search")
    expect.equality(pane_after("/"), "winter_dashboard")
    expect.equality(after("G") ~= top, true)
    expect.equality(after("gg"), top)
    expect.equality(pane_after("i"), "winter_search")
  end)
end

T["the search can be edited in normal mode, and stays one line"] = function()
  board.with("float", function(dashboard)
    local function query()
      return vim.api.nvim_buf_get_lines(0, 0, -1, false)
    end
    feed("/betaapi<Esc>")
    feed("dd")
    vim.api.nvim_exec_autocmds("TextChanged", { buffer = 0 })
    expect.equality({ vim.bo.filetype, query() }, { "winter_search", { "" } })
    expect.equality(selected(dashboard), "beta/api")
    feed("j")
    expect.equality(selected(dashboard), "beta/web")
    feed("p")
    vim.api.nvim_exec_autocmds("TextChanged", { buffer = 0 })
    expect.equality(query(), { "betaapi" })
    expect.equality(selected(dashboard), "beta/api")
  end)
end

T["earlier searches can be recalled"] = function()
  for _, query in ipairs({ "alphaapi", "betaweb" }) do
    board.with("float", function()
      feed("/" .. query .. "<Esc>")
    end)
  end
  board.with("float", function(dashboard)
    feed("i<Esc>")
    local function after(key)
      feed(key)
      return vim.api.nvim_get_current_line()
    end
    expect.equality(after("<C-Up>"), "betaweb")
    expect.equality(selected(dashboard), "beta/web")
    expect.equality(after("<C-Up>"), "alphaapi")
    expect.equality(after("<C-Down>"), "betaweb")
    expect.equality(after("<C-Down>"), "")
  end)
end

return T
