local expect = MiniTest.expect
local T = MiniTest.new_set()

local grid = require("winter.dashboard.grid")
local fixtures = require("support.fixtures")

local function find(laid, kind, env, repo)
  for _, cell in ipairs(laid.cells) do
    if cell.kind == kind and cell.env == env and cell.repo == repo then
      return cell
    end
  end
end

---The text of a cell, as the grid shows it.
local function text_of(laid, cell)
  return vim.trim(laid.lines[cell.row + 1]:sub(cell.col_start + 1, cell.col_end))
end

T["standalones come first, with their latest commits, then a column per environment"] = function()
  local laid = grid.build(fixtures.board_status, {
    workspace = { repo = "ws", branch = "main", ahead_origin = 3, behind_origin = 3, dirty = 0 },
    commits = { ws = "feat: first", canon = "docs: second" },
    badges = { alpha = { "●", "WinterDashAhead" } },
  })
  expect.equality(vim.list_slice(laid.lines, 1, 10), {
    "  Standalone Repositories",
    "",
    "  Repositories  Branch  Status   Latest Commit",
    "  ws            main    +3 -3    feat: first",
    "  canon         main    2 files  docs: second",
    "",
    "  Feature Repositories",
    "",
    "  Repositories              ● Alpha       Beta        ",
    "                            —             feat/x      ",
  })
end

T["every checkout is a cell, written as its status"] = function()
  local laid = grid.build(fixtures.board_status)
  expect.equality(text_of(laid, find(laid, "worktree", "beta", "api")), "+2")
  expect.equality(text_of(laid, find(laid, "worktree", "alpha", "web")), "1 file")
  expect.equality(text_of(laid, find(laid, "worktree", "alpha", "api")), "·")
  -- A standalone is selected along its whole row.
  expect.equality(text_of(laid, find(laid, "standalone", nil, "canon")):find("^canon +main +2 files") ~= nil, true)
  expect.equality(text_of(laid, find(laid, "env", "beta")):find("Beta") ~= nil, true)
  -- A repo whose source checkout is not clean says so.
  local status = vim.deepcopy(fixtures.board_status)
  status.projects = { { repo = "api", behind_origin = 1 }, { repo = "web" } }
  local marked = grid.build(status)
  expect.equality(text_of(marked, find(marked, "repo", nil, "api")), "api -1")
  expect.equality(text_of(marked, find(marked, "repo", nil, "web")), "web")
end

T["columns line up by display width, and highlights stay on their lines"] = function()
  local laid = grid.build(fixtures.board_status)
  local first = find(laid, "worktree", "beta", "api")
  for _, cell in ipairs({ first, find(laid, "worktree", "beta", "web"), find(laid, "env", "beta") }) do
    expect.equality(vim.api.nvim_strwidth(laid.lines[cell.row + 1]:sub(1, cell.col_start)), first.vcol)
  end
  for _, hl in ipairs(laid.highlights) do
    expect.equality(hl.col_end <= #laid.lines[hl.row + 1], true)
  end
end

T["a pinned repo and an environment's extensions are marked"] = function()
  local status = vim.deepcopy(fixtures.board_status)
  status.environments[1].worktrees[1].pinned = true
  status.environments[2].extensions = { docker = "D" }
  local laid = grid.build(status)
  local pinned = find(laid, "repo", nil, "api")
  expect.equality(laid.lines[pinned.row + 1]:find("\u{1F4CC}", 1, true) ~= nil, true)
  local badge = vim.iter(laid.highlights):find(function(hl)
    return hl.hl_group == "WinterDashBadge"
  end)
  local env = find(laid, "env", "beta")
  expect.equality(laid.lines[badge.row + 1]:sub(badge.col_start + 1, badge.col_end), " D")
  expect.equality(badge.row, env.row)
end

T["an environment without a feature branch or an upstream is drawn"] = function()
  local status = require("winter.status.document").parse([[
    {"environments":[{"name":"alpha","feature_branch":null,"worktrees":[
      {"repo":"winter","ahead":1,"upstream":null,"main_branch":"master","tracking_ref_present":false}]}],
     "projects":[],"standalones":[]}
  ]])
  local laid = grid.build(status)
  expect.equality(text_of(laid, find(laid, "worktree", "alpha", "winter")), "+1 [+]")
  expect.equality(table.concat(laid.lines, "\n"):find("(none)", 1, true) ~= nil, true)
end

T["titles are centered, and the legend keeps to the last line"] = function()
  expect.equality(
    grid.build(fixtures.board_status, { width = 101 }).lines[1],
    (" "):rep(39) .. "Standalone Repositories"
  )
  local tall = grid.build(fixtures.board_status, { width = 200, height = 40 })
  expect.equality(#tall.lines, 40)
  local before, legend = tall.lines[40]:match("^( +)(.*)$")
  expect.equality(legend:find("^%+N ahead of main") ~= nil, true)
  expect.equality(#before, math.floor((200 - vim.api.nvim_strwidth(legend)) / 2))
  local short = grid.build(fixtures.board_status, { width = 200, height = 5 })
  expect.equality(short.lines[#short.lines], tall.lines[40])
end

T["columns widen as far as there is room, from floors of 24 and 12"] = function()
  expect.equality(grid.relax({ 10, 30 }, { 20, 22 }, 100), { 20, 30 })
  expect.equality(grid.relax({ 10, 10 }, { 20, 30 }, 35), { 15, 20 })
  expect.equality(grid.relax({ 10, 10 }, { 20, 30 }, 15), { 10, 10 })
  local narrow = grid.build(fixtures.board_status, { width = 10 }, { repo = 1, other = 1 })
  local beta = find(narrow, "env", "beta")
  local alpha = find(narrow, "env", "alpha")
  expect.equality(alpha.vcol >= 2 + 24, true)
  expect.equality(beta.vcol - alpha.vcol >= 12, true)
  -- The configured comfortable widths are used when there is room.
  local wide = grid.build(fixtures.board_status, { width = 300 }, { repo = 50, other = 30 })
  expect.equality(find(wide, "env", "beta").vcol - find(wide, "env", "alpha").vcol, 30)
end

return T
