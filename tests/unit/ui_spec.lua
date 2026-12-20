local expect = MiniTest.expect
local T = MiniTest.new_set()

T["the help lists winter's keys of a pane, grouped by what they do"] = function()
  local entries = require("winter.ui.help").entries({
    { lhs = "b", desc = "Winter: go" },
    { lhs = "<M-a>", desc = "Winter: go" },
    { lhs = "x", desc = "other" },
  })
  expect.equality(entries, { { "<A-a> b", "go" } })
end

T["the inactive panes are a shade of the float's background"] = function()
  local highlights = require("winter.ui.highlights")
  expect.equality(highlights.shade(0x808080, 0.5), "#404040")
  expect.equality(highlights.shade(0xffffff, 1), "#ffffff")
end

T["a canvas keeps its spans on their lines, and pads by display width"] = function()
  local canvas = require("winter.ui.canvas")
  local out = canvas.canvas()
  out:add({ "·", "Comment" }, { " x" })
  out:add_commits({ { hash = "abc", age = "now", subject = "s" } })
  expect.equality(out.lines, { "· x", "", "Recent commits", "abc s  now" })
  expect.equality(out.spans[1], { 0, 0, #"·", "Comment" })
  expect.equality(canvas.pad("·", 3), "·  ")
end

return T
