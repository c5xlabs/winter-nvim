local expect = MiniTest.expect
local T = MiniTest.new_set()

local cli = require("winter.core.cli")
local fakes = require("support.fakes")

---A client over one result, and the argv it ran.
local function over(result, args)
  local runner = fakes.runner({ { "", result } })
  return fakes.clients(runner, args).cli, runner.calls
end

T["global args go right after the executable"] = function()
  local client = cli.new({ cmd = "w", args = { "--a", "--b" } })
  expect.equality(client:argv("status"), { "w", "--a", "--b", "workspace", "status", "--json" })
  expect.equality(client:argv("service", "up", "alpha"), { "w", "--a", "--b", "workspace", "service", "up", "alpha" })
  expect.equality(
    client:with_args({ "--offline" }):argv("dashboard"),
    { "w", "--a", "--b", "--offline", "workspace", "dashboard" }
  )
  expect.equality(client.args, { "--a", "--b" })
end

T["a Python source tree, selected with --winter=PATH, has its own spelling"] = function()
  local client = cli.new({ cmd = "winter", args = { "--winter=/src" } })
  expect.equality(cli.runs_python(client.args), true)
  expect.equality(cli.runs_python({}), false)
  expect.equality(client:argv("status"), { "winter", "--winter=/src", "ws", "status", "--json" })
  expect.equality(client:argv("worktrees"), { "winter", "--winter=/src", "ws", "worktrees", "--json" })
  expect.equality(client:argv("services"), { "winter", "--winter=/src", "service", "status", "--json" })
  expect.equality(client:argv("dashboard"), { "winter", "--winter=/src", "dashboard" })
end

T["status succeeds on any document, as it exits 1 when a checkout is dirty"] = function()
  local got
  over({ code = 1, stdout = '{"environments":[{"name":"a","feature_branch":null}]}' }):status("/r", function(s, e)
    got = { s, e }
  end)
  expect.equality(got[1].environments[1], { name = "a" })
  expect.equality(got[2], nil)
end

T["status fails without a document, with the reason"] = function()
  local got
  over({ code = 2, stderr = "no workspace here" }):status("/r", function(s, e)
    got = { s, e }
  end)
  expect.equality(got[1], nil)
  expect.equality(got[2]:find("no workspace here", 1, true) ~= nil, true)
end

T["worktrees are read, skipping entries without a label and a path"] = function()
  local got
  local client, calls = over(fakes.prints({
    { kind = "worktree", env = "alpha", repo = "api", label = "alpha/api", path = "/w/alpha/api" },
    { kind = "standalone", label = "canon" },
  }))
  client:worktrees("/w", function(items)
    got = items
  end)
  expect.equality(
    got,
    { { kind = "worktree", env = "alpha", repo = "api", label = "alpha/api", path = "/w/alpha/api" } }
  )
  expect.equality(calls[1], { "winter", "workspace", "inspect", "worktrees", "--json" })
  expect.equality({ cli.parse_worktrees("") }, { nil, "winter CLI returned empty output" })
  expect.equality(select(2, cli.parse_worktrees("nope")) ~= nil, true)
end

T["worktrees fail on a failed command"] = function()
  local got
  over({ code = 1, stdout = "[]", stderr = "broken" }):worktrees("/w", function(items, err)
    got = { items, err }
  end)
  expect.equality(got[1], nil)
  expect.equality(got[2]:find("broken", 1, true) ~= nil, true)
end

T["services come with the document as read, to tell when they change"] = function()
  local raw = vim.json.encode({ envs = { { env = "alpha", services = {} } } })
  local got
  over({ stdout = raw }):services("/w", function(...)
    got = { ... }
  end)
  expect.equality(got, { { { env = "alpha", services = {} } }, nil, raw })
  expect.equality(cli.parse_services("not json"), nil)
end

T["a service command reports only failure"] = function()
  local errs = {}
  local client, calls = over({ code = 0 })
  client:service("/w", "up", "alpha/api", function(err)
    errs[#errs + 1] = err or "ok"
  end)
  over({ code = 1, stderr = "refused" }):service("/w", "down", "alpha", function(err)
    errs[#errs + 1] = err
  end)
  expect.equality(calls[1], { "winter", "workspace", "service", "up", "alpha/api" })
  expect.equality(errs[1], "ok")
  expect.equality(errs[2]:find("refused", 1, true) ~= nil, true)
end

T["a command that cannot start is a failure, not an error"] = function()
  local got
  require("winter.core.process").system({ "winter-nvim-no-such-program" }, {}, function(result)
    got = result
  end)
  expect.equality(got.code, -1)
end

return T
