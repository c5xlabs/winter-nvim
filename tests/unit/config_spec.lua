local expect = MiniTest.expect
local T = MiniTest.new_set()

local config = require("winter.config")

local function valid(opts)
  return (pcall(config.validate, opts))
end

T["setup merges options over the defaults, which stay as they were"] = function()
  local winter = require("winter")
  winter.setup({ winter_cmd = "winter2", winter_args = { "--winter=/x" }, dashboard = { refresh = { status = 1000 } } })
  expect.equality(winter.config.winter_cmd, "winter2")
  expect.equality(winter.config.winter_args, { "--winter=/x" })
  expect.equality(winter.config.dashboard.refresh, { status = 1000, services = 5000 })
  expect.equality(winter.config.use_sessions, true)
  winter.setup()
  expect.equality(winter.config.winter_cmd, "winter")
  expect.equality(config.defaults.winter_cmd, "winter")
  expect.equality(config.defaults.dashboard.refresh.status, 30000)
end

T["validate accepts the documented options"] = function()
  expect.equality(
    valid({
      winter_cmd = "w",
      winter_args = {},
      diff = { mode = "staged", layout = "inline" },
      dashboard = {
        position = "tab",
        size = { width = 0.8, height = 40 },
        title = "T",
        keys = { x = false },
        service_keys = { x = "service_up" },
        refresh = { status = 1, services = 2 },
        columns = { repo = 30, other = 10 },
        services = { width = 40, beside_from = 100 },
        inactive_shade = { dark = 0.5, light = 0.9 },
      },
    }),
    true
  )
end

T["validate rejects what the plugin cannot use"] = function()
  for _, opts in ipairs({
    { winter_cmd = 1 },
    { winter_args = "x" },
    { diff = { mode = "everything" } },
    { diff = { layout = "sideways" } },
    { dashboard = { position = "bottom" } },
    { dashboard = { size = 15 } },
    { dashboard = { size = { width = 1, height = 0 } } },
    { dashboard = { refresh = { status = 0 } } },
    { dashboard = { columns = { repo = "wide" } } },
    { dashboard = { services = 50 } },
    { dashboard = { inactive_shade = { dark = 1.5 } } },
  }) do
    expect.equality({ opts, valid(opts) }, { opts, false })
  end
end

return T
