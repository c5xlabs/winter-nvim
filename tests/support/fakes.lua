-- Fake processes and the clients built over them. Results are delivered at once, so
-- a spec observes them as soon as the call returns.

local fixtures = require("support.fixtures")

local M = {}

---Run `fn` at once, in place of scheduling it.
function M.now(fn)
  fn()
end

---A runner that answers from `routes`: the first whose pattern is found in the
--- space-joined argv. A route is a result, or a function of the argv and `on_exit`
--- returning one; returning nothing, it answers later through `on_exit` itself.
--- Unrouted commands fail. Every argv is recorded in `runner.calls`.
---@param routes { [1]: string, [2]: table|fun(argv: string[]): table }[]
---@return winter.Runner|{ calls: string[][] }
function M.runner(routes)
  local calls = {}
  return setmetatable({ calls = calls }, {
    __call = function(_, argv, _, on_exit)
      calls[#calls + 1] = argv
      local line = table.concat(argv, " ")
      for _, route in ipairs(routes) do
        if line:find(route[1], 1, true) then
          local function reply(result)
            on_exit(vim.tbl_extend("keep", result, { code = 0, stdout = "", stderr = "" }))
          end
          local result = route[2]
          if type(result) == "function" then
            result = result(argv, reply)
          end
          return result and reply(result)
        end
      end
      on_exit({ code = 1, stdout = "", stderr = "unrouted: " .. line })
    end,
  })
end

---A successful result printing `value`: JSON for a table, lines for a list of strings.
function M.prints(value)
  if type(value) == "table" and type(value[1]) == "string" then
    return { stdout = table.concat(value, "\n") .. "\n" }
  end
  return { stdout = type(value) == "string" and value or vim.json.encode(value) }
end

---The routes of a workspace at `root` showing `status`.
---@param root string
---@param status table
---@param extra? { [1]: string, [2]: table|function }[] routes tried first
function M.workspace_routes(root, status, extra)
  return vim.list_extend(vim.deepcopy(extra or {}), {
    { "workspace status", M.prints(status) },
    { "inspect worktrees", M.prints(fixtures.worktrees(root)) },
    { "service status", M.prints({ envs = {} }) },
    { "status --porcelain=v2", M.prints(fixtures.porcelain) },
    { " log ", M.prints({ "abc\t2 days ago\tfeat: latest" }) },
  })
end

---Clients over a runner, delivering at once.
---@param runner winter.Runner
---@param args? string[] global winter args
---@return { cli: winter.Cli, git: winter.Git }
function M.clients(runner, args)
  return {
    cli = require("winter.core.cli").new({ cmd = "winter", args = args, runner = runner, schedule = M.now }),
    git = require("winter.core.git").new({ runner = runner, schedule = M.now }),
  }
end

return M
