---@mod winter.core.process Running programs
---@brief [[
--- The one place that starts processes. Clients of the CLI and of git take a
--- runner, so tests hand them a fake one and nothing is ever spawned there.
---@brief ]]

local M = {}

---@class winter.ProcessResult
---@field code integer exit code; -1 when the program could not start
---@field stdout string
---@field stderr string

---Runs `argv` and calls `on_exit` with the result, from libuv's context.
---@alias winter.Runner fun(argv: string[], opts: { cwd?: string }, on_exit: fun(result: winter.ProcessResult))

---The real runner, over `vim.system`.
---@type winter.Runner
function M.system(argv, opts, on_exit)
  local ok, err = pcall(vim.system, argv, { cwd = opts.cwd, text = true }, function(result)
    on_exit({ code = result.code, stdout = result.stdout or "", stderr = result.stderr or "" })
  end)
  if not ok then
    on_exit({ code = -1, stdout = "", stderr = tostring(err) })
  end
end

---Run `argv` and deliver its output lines and exit code on the main loop.
---@param runner winter.Runner
---@param argv string[]
---@param opts { cwd?: string, schedule?: fun(fn: fun()) }
---@param on_done fun(lines: string[], code: integer)
function M.collect(runner, argv, opts, on_done)
  local schedule = opts.schedule or vim.schedule
  runner(argv, { cwd = opts.cwd }, function(result)
    schedule(function()
      on_done(M.lines(result.stdout), result.code)
    end)
  end)
end

---Split output into its non-empty lines.
---@param text string
---@return string[]
function M.lines(text)
  return vim.split(text or "", "\n", { trimempty = true })
end

---Why a run failed, in one line for a notification.
---@param result winter.ProcessResult
---@param program string
---@return string
function M.reason(result, program)
  local stderr = vim.trim(result.stderr or "")
  if stderr ~= "" then
    return stderr
  end
  return ("%s exited with code %d"):format(program, result.code)
end

return M
