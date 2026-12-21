local expect = MiniTest.expect
local T = MiniTest.new_set()

local grid = require("winter.dashboard.grid")
local navigation = require("winter.dashboard.navigation")
local search = require("winter.dashboard.search")
local fixtures = require("support.fixtures")

local laid = grid.build(fixtures.board_status)

local function find(kind, env, repo)
  return navigation.find(laid.cells, { kind = kind, env = env, repo = repo })
end

local function labels(cells)
  return vim.tbl_map(navigation.label, cells)
end

T["labels are where the cells live, relative to the workspace"] = function()
  expect.equality(
    labels({
      find("env", "beta"),
      find("worktree", "beta", "api"),
      find("repo", nil, "api"),
      find("standalone", nil, "canon"),
    }),
    { "beta", "beta/api", "projects/api", "canon" }
  )
end

T["step walks every kind of cell and stops at the edges"] = function()
  local function walk(path)
    local cell = find("worktree", "alpha", "api")
    for dir in path:gmatch(".") do
      cell = cell and navigation.step(laid.cells, cell, dir)
    end
    return cell and navigation.label(cell)
  end
  expect.equality(walk("l"), "beta/api")
  expect.equality(walk("lj"), "beta/web")
  expect.equality(walk("lk"), "beta")
  expect.equality(walk("h"), "projects/api")
  expect.equality(walk("kk"), "canon")
  for _, past in ipairs({ "hh", "ll", "jj", "kkk" }) do
    expect.equality({ past, walk(past) }, { past, nil })
  end
end

T["the cell at a position is the one under it, or left of it"] = function()
  local cell = find("worktree", "beta", "web")
  expect.equality(navigation.at(laid.cells, cell.row, cell.col_start + 1), cell)
  expect.equality(navigation.at(laid.cells, cell.row, cell.col_start - 1).env, "alpha")
  expect.equality(navigation.at(laid.cells, 0, 0), nil)
end

T["rows move in the column, stopping at the ends"] = function()
  local from = find("worktree", "beta", "api")
  expect.equality(navigation.label(navigation.rows(laid.cells, from, 1)), "beta/web")
  expect.equality(navigation.label(navigation.rows(laid.cells, from, 99)), "beta/web")
  expect.equality(navigation.label(navigation.rows(laid.cells, from, -99)) ~= "beta/api", true)
end

T["matches read top to bottom, left to right, from the best one"] = function()
  local found = search.match("api", laid.cells)
  expect.equality(navigation.label(found.best), "projects/api")
  expect.equality(labels(found.list), { "projects/api", "alpha/api", "beta/api" })
  expect.equality(
    labels(navigation.reading_order({ find("worktree", "beta", "web"), find("worktree", "alpha", "api") })),
    {
      "alpha/api",
      "beta/web",
    }
  )
  expect.equality(search.match("zzz", laid.cells), { list = {} })
end

T["cycling goes around, and starts from the first when off the list"] = function()
  local list = { find("worktree", "alpha", "api"), find("worktree", "beta", "api") }
  expect.equality(navigation.label(navigation.cycle(list, list[2], 1)), "alpha/api")
  expect.equality(navigation.label(navigation.cycle(list, list[1], -1)), "beta/api")
  expect.equality(navigation.label(navigation.cycle(list, find("standalone", nil, "canon"), 1)), "alpha/api")
  expect.equality(navigation.cycle({}, list[1], 1), nil)
end

return T
