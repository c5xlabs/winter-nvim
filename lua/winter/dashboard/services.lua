---@mod winter.dashboard.services The services pane, laid out, and what is selected there
---@brief [[
--- Pure. A scope is the workspace or an environment. Its title line stands for all
--- of its services, and each service has a line of its own; any of those lines
--- can be selected and acted on.
---@brief ]]

local canvas = require("winter.ui.canvas")

local M = {}

local STATE = {
  running = { "run", "WinterDashAhead" },
  stopped = { "off", "WinterDashBehind" },
}
local BADGE = {
  up = { "●", "WinterDashAhead" },
  partial = { "◐", "WinterDashBehind" },
  down = { "○", "WinterDashClean" },
  unknown = { "—", "WinterDashClean" },
}

---@class winter.ServiceTarget A whole scope, or one service in it.
---@field env string
---@field service? string

---@class winter.ServiceLine: winter.ServiceTarget
---@field line integer 0-based

---How much of a scope runs.
---@param scope winter.ServiceScope
---@return { [1]: string, [2]: string } badge text and group
function M.badge(scope)
  local running, stopped, unknown = 0, 0, 0
  for _, service in ipairs(scope.services or {}) do
    if service.state == "running" then
      running = running + 1
    elseif service.state == "stopped" then
      stopped = stopped + 1
    else
      unknown = unknown + 1
    end
  end
  if unknown > 0 or running + stopped == 0 then
    return BADGE.unknown
  end
  return stopped == 0 and BADGE.up or running == 0 and BADGE.down or BADGE.partial
end

---Badges by environment.
---@param scopes winter.ServiceScope[]
---@return table<string, { [1]: string, [2]: string }>
function M.badges(scopes)
  local badges = {}
  for _, scope in ipairs(scopes) do
    badges[scope.env] = M.badge(scope)
  end
  return badges
end

---Lay out every scope: the workspace first, then the environments in `order`.
---@param scopes winter.ServiceScope[]
---@param order string[] environment names
---@return winter.Canvas
---@return winter.ServiceLine[] lines that can be selected, top to bottom
function M.build(scopes, order)
  local out, lines = canvas.canvas(), {}
  local rank = { workspace = 0 }
  for index, name in ipairs(order) do
    rank[name] = index
  end
  local sorted, name_width = {}, #"Service"
  for index, scope in ipairs(scopes) do
    sorted[index] = { scope = scope, rank = rank[scope.env] or #order + index }
    for _, service in ipairs(scope.services or {}) do
      name_width = math.max(name_width, vim.api.nvim_strwidth(service.name))
    end
  end
  table.sort(sorted, function(a, b)
    return a.rank < b.rank
  end)
  local function column(text, w)
    return canvas.pad(text, w + 2)
  end

  out:add({ "    " .. column("Service", name_width) .. "State  Health     Ports", "WinterDashHeader" })
  if #sorted == 0 then
    out:add({ "    none declared", "WinterDashClean" })
  end
  for _, entry in ipairs(sorted) do
    local scope = entry.scope
    lines[#lines + 1] = { line = #out.lines, env = scope.env }
    out:add(
      { "  " },
      M.badge(scope),
      { " " .. scope.env:sub(1, 1):upper() .. scope.env:sub(2), "WinterDashHeader" },
      { scope.port_base and ("  ports from %d"):format(scope.port_base) or "", "WinterDashClean" }
    )
    for _, service in ipairs(scope.services or {}) do
      local state = STATE[service.state] or { "?", "WinterDashUnborn" }
      -- A stopped service fails its health check by definition, which says nothing.
      local health = service.state == "running" and service.health or "—"
      local health_hl = health == "healthy" and "WinterDashAhead"
        or health == "unhealthy" and "WinterDashDirty"
        or "WinterDashClean"
      local ports = type(service.ports) == "table" and #service.ports > 0 and table.concat(service.ports, ", ") or "—"
      lines[#lines + 1] = { line = #out.lines, env = scope.env, service = service.name }
      out:add(
        { "    " .. column(service.name, name_width) },
        { column(state[1], 5), state[2] },
        { column(health, 9), health_hl },
        { ports, ports == "—" and "WinterDashClean" or nil }
      )
    end
    out:add({ "" })
  end
  return out, lines
end

---Whether two targets are the same.
---@param a winter.ServiceTarget|nil
---@param b winter.ServiceTarget|nil
---@return boolean
function M.same(a, b)
  return a ~= nil and b ~= nil and a.env == b.env and a.service == b.service
end

---The line of a target, or the first line when it is not there.
---@param lines winter.ServiceLine[]
---@param target winter.ServiceTarget|nil
---@return winter.ServiceLine|nil
function M.resolve(lines, target)
  for _, line in ipairs(lines) do
    if M.same(line, target) then
      return line
    end
  end
  return lines[1]
end

---The line `delta` selectable lines away from a target, stopping at the ends; with
--- `to_end`, the first (delta < 0) or the last line.
---@param lines winter.ServiceLine[]
---@param target winter.ServiceTarget|nil
---@param delta integer
---@param to_end? boolean
---@return winter.ServiceLine|nil
function M.step(lines, target, delta, to_end)
  local at = 1
  for index, line in ipairs(lines) do
    at = M.same(line, target) and index or at
  end
  at = to_end and (delta < 0 and 1 or #lines) or at + delta
  return lines[math.max(1, math.min(#lines, at))]
end

---The last line a target covers: a scope covers its services.
---@param lines winter.ServiceLine[]
---@param target winter.ServiceLine
---@return integer
function M.last_line(lines, target)
  local last = target.line
  if not target.service then
    for _, line in ipairs(lines) do
      last = line.env == target.env and math.max(last, line.line) or last
    end
  end
  return last
end

---The pattern the CLI takes for a target.
---@param target winter.ServiceTarget
---@return string
function M.pattern(target)
  return target.service and (target.env .. "/" .. target.service) or target.env
end

-- What each command is called while it runs, and once it is done.
M.VERBS = {
  up = { "Starting", "Started" },
  down = { "Stopping", "Stopped" },
  restart = { "Restarting", "Restarted" },
}

return M
