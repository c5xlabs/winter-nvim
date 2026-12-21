local expect = MiniTest.expect
local T = MiniTest.new_set()

local layout = require("winter.dashboard.layout")

local size = { width = 0.9, height = 0.9 }
local opts = { services_width = 50, beside_from = 120 }

T["on a wide screen the services go beside the box of the search and the grid"] = function()
  local wide = layout.place(300, 70, size, opts)
  expect.equality(wide.beside, true)
  expect.equality(wide.prompt, { row = 3, col = 15, width = 216, height = 1 })
  expect.equality(wide.grid, { row = 6, col = 15, width = 216, height = 59 })
  expect.equality(wide.services, { row = 3, col = 233, width = 50, height = 61 })
  expect.equality(wide.grid.row + wide.grid.height, wide.services.row + 1 + wide.services.height)
end

T["on a narrow screen they go below, as wide as the box"] = function()
  local narrow = layout.place(100, 40, size, opts)
  expect.equality(narrow.beside, false)
  expect.equality(narrow.services.row, narrow.grid.row + narrow.grid.height + 1)
  expect.equality(narrow.services.width, narrow.prompt.width)
end

T["the services go beside from an editor width, whatever the size of the float"] = function()
  local placed = layout.place(130, 50, size, { services_width = 50, beside_from = 120 })
  expect.equality({ placed.beside, placed.services.width }, { true, 50 })
  expect.equality(layout.place(110, 50, { width = 1, height = 1 }, opts).beside, false)
end

T["the width of the services and where they go beside are settings"] = function()
  local placed = layout.place(300, 70, size, { services_width = 30, beside_from = 400 })
  expect.equality(placed.beside, false)
  expect.equality(layout.place(300, 70, size, { services_width = 30, beside_from = 100 }).services.width, 30)
end

T["the services go below when beside them the grid would be too narrow"] = function()
  local placed = layout.place(60, 40, { width = 1, height = 1 }, { services_width = 50, beside_from = 40 })
  expect.equality(placed.beside, false)
  expect.equality(placed.prompt.width, 58)
  local tiny = layout.place(3, 3, { width = 1, height = 1 }, opts)
  for _, pane in ipairs({ "prompt", "grid", "services" }) do
    expect.equality({ pane, tiny[pane].width >= 1, tiny[pane].height >= 1 }, { pane, true, true })
  end
end

T["sizes above 1 are cells"] = function()
  local placed = layout.place(300, 70, { width = 100, height = 30 }, opts)
  expect.equality({ placed.beside, placed.prompt.width, placed.prompt.row }, { true, 46, 20 })
end

return T
