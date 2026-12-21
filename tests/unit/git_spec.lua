local expect = MiniTest.expect
local T = MiniTest.new_set()

local fakes = require("support.fakes")
local fixtures = require("support.fixtures")

T["git runs in the checkout without optional locks"] = function()
  local runner = fakes.runner({ { "porcelain", fakes.prints(fixtures.porcelain) } })
  local got
  fakes.clients(runner).git:porcelain("/w/canon", function(lines)
    got = lines
  end)
  expect.equality(
    runner.calls[1],
    { "git", "--no-optional-locks", "-C", "/w/canon", "status", "--porcelain=v2", "--branch" }
  )
  expect.equality(got, fixtures.porcelain)
end

T["a failed git command delivers nil"] = function()
  local got = false
  fakes.clients(fakes.runner({})).git:short_status("/gone", function(lines)
    got = lines
  end)
  expect.equality(got, nil)
end

T["the log is read into commits"] = function()
  local runner = fakes.runner({ { " log ", fakes.prints({ "abc\t2 days ago\tfix: a\tb", "junk" }) } })
  local got
  fakes.clients(runner).git:log("/w", 3, function(commits)
    got = commits
  end)
  expect.equality(got, { { hash = "abc", age = "2 days ago", subject = "fix: a\tb" } })
  expect.equality(runner.calls[1][6], "-n")
  expect.equality(runner.calls[1][7], "3")
end

T["the remote URL is the first line"] = function()
  local runner = fakes.runner({ { "remote.origin.url", fakes.prints({ "git@host:me/ws.git" }) } })
  local got
  fakes.clients(runner).git:remote_url("/w", function(url)
    got = url
  end)
  expect.equality(got, "git@host:me/ws.git")
end

return T
