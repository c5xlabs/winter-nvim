local expect = MiniTest.expect
local T = MiniTest.new_set()

local cells = require("winter.status.cells")
local document = require("winter.status.document")
local fixtures = require("support.fixtures")

---The text of a cell and the group of each span, as `text|group,group`.
local function shown(cell)
  return cell.text
    .. "|"
    .. table.concat(
      vim.tbl_map(function(span)
        return span[3]
      end, cell.spans),
      ","
    )
end

T["a document's nulls are nil, and a bad one is an error"] = function()
  expect.equality(document.parse('{"a":null,"b":[1]}'), { b = { 1 } })
  expect.equality({ document.parse("") }, { nil, "winter CLI returned empty output" })
  expect.equality(select(2, document.parse("{")) ~= nil, true)
  expect.equality(select(2, document.parse("3")), "winter CLI JSON is not an object")
end

T["a checkout is read from git's porcelain"] = function()
  expect.equality(
    document.checkout("ws", fixtures.porcelain),
    { repo = "ws", branch = "main", ahead_origin = 2, behind_origin = 1, dirty = 2 }
  )
end

T["repos are indexed in the order the environments first list them"] = function()
  local index = document.repos({
    environments = {
      { name = "a", worktrees = { { repo = "web" }, { repo = "api", pinned = true } } },
      { name = "b", worktrees = { { repo = "cli" }, { repo = "web" } } },
    },
  })
  expect.equality(index.repos, { "web", "api", "cli" })
  expect.equality(index.pinned, { api = true })
  expect.equality(index.by_env.b.cli, { repo = "cli" })
end

T["a worktree's cell says what is ahead, behind and uncommitted"] = function()
  expect.equality(shown(cells.worktree({})), "·|WinterDashClean")
  expect.equality(shown(cells.worktree({ ahead = 2 })), "+2|WinterDashAhead")
  expect.equality(shown(cells.worktree({ behind = 3 })), "-3|WinterDashBehind")
  expect.equality(shown(cells.worktree({ dirty = 1 })), "1 file|WinterDashDirty")
  expect.equality(
    shown(cells.worktree({ ahead = 1, behind = 1, dirty = 5 })),
    "+1 -1 5 files|WinterDashAhead,WinterDashBehind,WinterDashDirty"
  )
end

T["tracking markers show only for a branch that tracks something else than main"] = function()
  local base = { main_branch = "master", tracking_ahead = 3, tracking_behind = 2 }
  local feature = vim.tbl_extend("force", base, { upstream = "origin/feature", ahead = 1 })
  expect.equality(shown(cells.worktree(feature)), "+1 [+3, -2]|WinterDashAhead,WinterDashDiverged")
  local main = vim.tbl_extend("force", base, { upstream = "origin/master", behind = 2 })
  expect.equality(shown(cells.worktree(main)), "-2|WinterDashBehind")
  -- An older CLI leaves out main_branch: the markers show, as they used to.
  expect.equality(shown(cells.worktree({ upstream = "origin/master", tracking_ahead = 1 })), " [+1]|WinterDashDiverged")
end

T["commits without an upstream show the unborn marker"] = function()
  local unborn = { ahead = 1, main_branch = "master", tracking_ref_present = false }
  expect.equality(shown(cells.worktree(unborn)), "+1 [+]|WinterDashAhead,WinterDashUnborn")
  expect.equality(shown(cells.worktree({ tracking_ref_present = false })), "·|WinterDashClean")
end

T["the most pressing group of a cell comes first"] = function()
  expect.equality(cells.most_pressing(cells.worktree({ ahead = 1, behind = 1, dirty = 1 })), "WinterDashDirty")
  expect.equality(cells.most_pressing(cells.worktree({ ahead = 1, behind = 1 })), "WinterDashBehind")
  expect.equality(cells.most_pressing(cells.worktree({})), nil)
  expect.equality(cells.most_pressing(nil), nil)
end

T["trimming a lone marker moves its spans along"] = function()
  local cell = cells.trim(cells.worktree({ upstream = "origin/x", tracking_behind = 2 }))
  expect.equality(cell, { text = "[-2]", spans = { { 0, 4, "WinterDashDiverged" } } })
end

T["the cells of a document are keyed by label"] = function()
  local by_label = cells.of_status(fixtures.board_status)
  expect.equality(by_label["beta/api"].text, "+2")
  expect.equality(by_label["alpha/web"].text, "1 file")
  expect.equality(by_label.canon.text, "2 files")
  expect.equality(cells.is_clean(by_label["alpha/api"]), true)
end

return T
