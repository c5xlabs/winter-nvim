local expect = MiniTest.expect
local T = MiniTest.new_set()

local services = require("winter.dashboard.services")

local scopes = {
  { env = "beta", port_base = 7040, services = { { name = "api", state = "stopped", health = "unhealthy" } } },
  {
    env = "alpha",
    port_base = 7020,
    services = {
      { name = "api", state = "running", health = "healthy", ports = { 7021, 7022 } },
      { name = "worker", state = "stopped", health = "unknown", ports = {} },
    },
  },
  { env = "workspace", services = { { name = "db", state = "running", health = "unhealthy", ports = {} } } },
}

T["scopes are laid out workspace first, with a badge for how much runs"] = function()
  local out, lines = services.build(scopes, { "alpha", "beta" })
  expect.equality(out.lines, {
    "    Service  State  Health     Ports",
    "  ● Workspace",
    "    db       run    unhealthy  —",
    "",
    "  ◐ Alpha  ports from 7020",
    "    api      run    healthy    7021, 7022",
    "    worker   off    —          —",
    "",
    "  ○ Beta  ports from 7040",
    "    api      off    —          —",
    "",
  })
  expect.equality(lines[3], { line = 4, env = "alpha" })
  expect.equality(lines[4], { line = 5, env = "alpha", service = "api" })
  expect.equality(services.build({}, {}).lines[2], "    none declared")
end

T["the selection steps between lines, and a scope covers its services"] = function()
  local _, lines = services.build(scopes, { "alpha", "beta" })
  local alpha = { env = "alpha" }
  expect.equality(services.step(lines, alpha, 1), { line = 5, env = "alpha", service = "api" })
  expect.equality(services.step(lines, alpha, -99), lines[1])
  expect.equality(services.step(lines, alpha, 1, true), lines[#lines])
  expect.equality(services.resolve(lines, { env = "gone" }), lines[1])
  expect.equality(services.last_line(lines, services.resolve(lines, alpha)), 6)
  expect.equality(services.pattern({ env = "alpha" }), "alpha")
  expect.equality(services.pattern({ env = "alpha", service = "api" }), "alpha/api")
end

return T
