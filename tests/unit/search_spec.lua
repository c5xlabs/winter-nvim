local expect = MiniTest.expect
local T = MiniTest.new_set()

local fuzzy = require("winter.dashboard.fuzzy")
local search = require("winter.dashboard.search")

T["an environment and a repo can be typed as one word"] = function()
  local texts = {
    "winter-context-planning",
    "winter-context",
    "alpha/winter-context",
    "beta/winter",
    "beta/winter-context-planning",
    "beta/winter-context",
    "beta",
  }
  local function names(query)
    return vim.tbl_map(function(index)
      return texts[index]
    end, fuzzy.match(query, texts))
  end
  local context = { "beta/winter-context", "beta/winter-context-planning" }
  expect.equality(names("betacontext"), context)
  expect.equality(names("BetaContext"), context)
  expect.equality(names("context beta"), context)
  expect.equality(names("beta")[1], "beta")
  expect.equality(names("context")[1], "winter-context")
  expect.equality(names("zzz"), {})
  expect.equality(names(" "), {})
end

T["a search is one line: pasted lines are joined"] = function()
  expect.equality({ search.query_of({ "abc" }) }, { "abc", false })
  expect.equality({ search.query_of({ "beta", "web " }) }, { "beta web", true })
  expect.equality({ search.query_of({}) }, { "", false })
  expect.equality(search.is_blank("  "), true)
end

T["earlier searches are recalled newest first, then empty again"] = function()
  local history = search.history()
  for _, query in ipairs({ "alphaapi", " ", "betaweb", "betaweb" }) do
    history:push(query)
  end
  expect.equality(history.entries, { "alphaapi", "betaweb" })
  local recalled = {}
  for _, delta in ipairs({ -1, -1, -1, 1, 1, 1 }) do
    recalled[#recalled + 1] = history:recall(delta)
  end
  expect.equality(recalled, { "betaweb", "alphaapi", "alphaapi", "betaweb", "", "" })
  history:push("gamma")
  expect.equality(history:recall(-1), "gamma")
end

return T
