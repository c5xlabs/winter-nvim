---@mod winter.services Service states for the dashboard
---@brief [[
--- Reads `winter workspace service status --json` and lays it out. Nothing here
--- starts or stops a service.
---@brief ]]

local M = {}

---@class winter.ServiceScope
---@field env string environment name, or "workspace"
---@field port_base integer|nil
---@field services { name: string, state: string, health: string, ports: integer[] }[]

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

---Decode the status document.
---@param json string
---@return winter.ServiceScope[]|nil scopes
function M.parse(json)
  local ok, doc = pcall(vim.json.decode, json, { luanil = { object = true } })
  if not ok or type(doc) ~= "table" or type(doc.envs) ~= "table" then
    return nil
  end
  return doc.envs
end

---How much of a scope is running.
---@param scope winter.ServiceScope
---@return { [1]: string, [2]: string } badge text and highlight group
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

---Lay out every scope: the workspace first, then environments in `order`.
---@param scopes winter.ServiceScope[]
---@param order string[] environment names
---@return winter.Canvas canvas
---@return table<string, { first: integer, last: integer }> rows 0-based lines of each scope
---@return { line: integer, env: string, service?: string }[] items what can be selected: a
--- scope's title line stands for all of it, then each of its services
function M.build(scopes, order)
  local canvas, rows, items = require("winter.preview").canvas(), {}, {}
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
  local function pad(text, width)
    return text .. (" "):rep(width - vim.api.nvim_strwidth(text) + 2)
  end

  canvas:add({ "    " .. pad("Service", name_width) .. "State  Health     Ports", "WinterDashHeader" })
  if #sorted == 0 then
    canvas:add({ "    none declared", "WinterDashClean" })
  end
  for _, entry in ipairs(sorted) do
    local scope = entry.scope
    local badge = M.badge(scope)
    local title = scope.env:sub(1, 1):upper() .. scope.env:sub(2)
    local first = #canvas.lines
    items[#items + 1] = { line = first, env = scope.env }
    canvas:add(
      { "  " },
      badge,
      { " " .. title, "WinterDashHeader" },
      { scope.port_base and ("  ports from %d"):format(scope.port_base) or "", "WinterDashClean" }
    )
    for _, service in ipairs(scope.services or {}) do
      local state = STATE[service.state] or { "?", "WinterDashUnborn" }
      -- A stopped service fails its health check by definition, so that says nothing.
      local health = service.state == "running" and service.health or "—"
      local health_hl = health == "healthy" and "WinterDashAhead"
        or health == "unhealthy" and "WinterDashDirty"
        or "WinterDashClean"
      items[#items + 1] = { line = #canvas.lines, env = scope.env, service = service.name }
      local ports = type(service.ports) == "table" and #service.ports > 0 and table.concat(service.ports, ", ") or "—"
      canvas:add(
        { "    " .. pad(service.name, name_width) },
        { pad(state[1], 5), state[2] },
        { pad(health, 9), health_hl },
        { ports, ports == "—" and "WinterDashClean" or nil }
      )
    end
    rows[scope.env] = { first = first, last = #canvas.lines - 1 }
    canvas:add({ "" })
  end
  return canvas, rows, items
end

---The pattern the CLI takes for a selected line: a whole scope, or one service in it.
---@param item { env: string, service?: string }
---@return string
function M.pattern(item)
  return item.service and (item.env .. "/" .. item.service) or item.env
end

---Start, stop or restart services. `on_done` runs on the main loop with nil, or the reason
--- it failed.
---@param root string
---@param cfg Winter.Config
---@param global_args string[]
---@param verb "up"|"down"|"restart"
---@param pattern string as from `M.pattern`
---@param on_done fun(err: string|nil)
function M.act(root, cfg, global_args, verb, pattern, on_done)
  local cli = require("winter.cli")
  local subcommand = { "service", verb, pattern }
  if not cli.runs_python(global_args) then
    table.insert(subcommand, 1, "workspace")
  end
  local argv = cli.build_argv(cfg.winter_cmd, global_args, subcommand)
  local ok, err = pcall(vim.system, argv, { cwd = root, text = true }, function(result)
    vim.schedule(function()
      if result.code == 0 then
        on_done(nil)
      else
        local reason = vim.trim(result.stderr or "")
        on_done(reason ~= "" and reason or ("winter exited with code %d"):format(result.code))
      end
    end)
  end)
  if not ok then
    on_done(tostring(err))
  end
end

---Read the states. `on_done` runs on the main loop with the raw document, or nil
--- and the reason.
---@param root string
---@param cfg Winter.Config
---@param global_args string[]
---@param on_done fun(json: string|nil, err: string|nil)
function M.fetch(root, cfg, global_args, on_done)
  local cli = require("winter.cli")
  local subcommand = { "service", "status", "--json" }
  if not cli.runs_python(global_args) then
    table.insert(subcommand, 1, "workspace")
  end
  local argv = cli.build_argv(cfg.winter_cmd, global_args, subcommand)
  local ok, err = pcall(vim.system, argv, { cwd = root, text = true }, function(result)
    vim.schedule(function()
      if M.parse(result.stdout or "") then
        on_done(result.stdout)
      else
        local reason = vim.trim(result.stderr or "")
        on_done(nil, reason ~= "" and reason or ("winter exited with code %d"):format(result.code))
      end
    end)
  end)
  if not ok then
    on_done(nil, tostring(err))
  end
end

return M
