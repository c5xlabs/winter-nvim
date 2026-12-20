---@mod winter.dashboard.keymaps The dashboard's keys
---@brief [[
--- Keys that move between cells and panes are fixed. The rest are actions, from
--- `winter.dashboard.actions` and the config, so that any of them can be changed.
--- Keys that type nothing, such as `<C-…>` and `<CR>`, also work in the search box.
--- Global mappings are kept out of all three buffers, except winter's own.
---@brief ]]

local actions = require("winter.dashboard.actions")

local M = {}

local DIRECTIONS = { h = "left", j = "down", k = "up", l = "right" }
local PANE_DIRECTIONS = { h = "left", j = "below", k = "above", l = "right" }
local ARROWS = { h = "<Left>", j = "<Down>", k = "<Up>", l = "<Right>" }

-- Keys of the grid that also work in the search box, in normal mode.
local ALSO_IN_BOX = { gg = true, G = true, ["?"] = true }

---Spell a key one way, so that `<C-n>` and `<c-n>` are the same key.
---@param key string
---@return string
function M.normalize(key)
  return vim.fn.keytrans(vim.api.nvim_replace_termcodes(key, true, true, true))
end

---Merge key tables, later ones over earlier ones, by normalized key.
---@param ... table<string, any>
---@return table<string, any>
function M.merge(...)
  local keys = {}
  for _, set in ipairs({ ... }) do
    for key, binding in pairs(set) do
      keys[M.normalize(key)] = binding
    end
  end
  return keys
end

---Whether a key in the search box would type something, rather than act.
---@param key string normalized
---@return boolean
local function types(key)
  return not (key:find("^<[CMDST]%-") or key == "<Tab>")
end

---@param view winter.DashView
---@param board winter.DashBoard
---@param config Winter.DashboardConfig
function M.install(view, board, config)
  local grid, prompt, services = view.grid_buf, view.prompt_buf, view.services_buf
  local all = { grid, prompt, services }
  -- The grid's buffer is kept between uses: take off what an earlier config mapped.
  for _, mode in ipairs({ "n", "i" }) do
    for _, keymap in ipairs(vim.api.nvim_buf_get_keymap(grid, mode)) do
      if keymap.desc and vim.startswith(keymap.desc, "Winter: ") then
        pcall(vim.keymap.del, mode, keymap.lhs, { buffer = grid })
      end
    end
  end

  ---@param key string
  ---@param fn fun()
  ---@param desc string
  ---@param buffer integer
  ---@param mode? string|string[]
  local function map(key, fn, desc, buffer, mode)
    if buffer == prompt then
      -- Act on what was typed, even when Neovim has not reported it yet.
      local action = fn
      fn = function()
        board.take_query()
        action()
      end
    end
    vim.keymap.set(mode or "n", key, fn, { buffer = buffer, nowait = true, silent = true, desc = "Winter: " .. desc })
  end

  -- Between cells: hjkl and the arrows in the grid; with Ctrl, also while typing.
  for dir, name in pairs(DIRECTIONS) do
    local function move()
      board.move(dir)
    end
    local desc = "move " .. name
    map(dir, move, desc, grid)
    map(ARROWS[dir], move, desc, grid)
    map(("<C-%s>"):format(dir), move, desc, prompt, { "n", "i" })
    if view.float then
      map(("<C-%s>"):format(dir), move, desc, grid)
    end
    if dir == "j" or dir == "k" then
      -- The box has one line, so in normal mode these are free.
      map(dir, move, desc, prompt)
    end
  end

  -- Between panes. Neovim's window keys would reach the windows behind a float; in a
  -- tab they work as they are.
  for dir, name in pairs(view.float and PANE_DIRECTIONS or {}) do
    local function go()
      board.go(dir)
    end
    for _, buf in ipairs(all) do
      map(("<C-w>%s"):format(dir), go, "go to the pane " .. name, buf)
      map(("<C-w><C-%s>"):format(dir), go, "go to the pane " .. name, buf)
    end
    -- Up and down select among the services; sideways leads out of there.
    if dir == "h" or dir == "l" then
      map(("<C-%s>"):format(dir), go, "go to the pane " .. name, services)
    end
  end
  for _, buf in ipairs(all) do
    -- In insert mode too: <A-w> can outlast leaving the box by a key, and there an
    -- unmapped <A-w> is <Esc> and then w.
    map("<A-w>", board.cycle, "go to the next pane", buf, { "n", "i" })
    if view.float then
      map("<C-w>w", board.cycle, "go to the next pane", buf)
      map("<C-w><C-w>", board.cycle, "go to the next pane", buf)
    end
    -- Ctrl-? as a GUI sends it: Ctrl with ?. Mapped as it is, since normalizing it
    -- would make it the DEL that terminals send for Backspace.
    map("<C-?>", board.help, "help", buf, buf == prompt and { "n", "i" } or "n")
  end

  -- The search box. Ending insert mode stays there, to edit the search.
  map("<Esc>", function()
    require("winter.dashboard").close()
  end, "close", prompt)
  map("q", function()
    require("winter.dashboard").close()
  end, "close", prompt)
  map("/", board.to_grid, "go to the grid", prompt)
  map("<Down>", function()
    board.find(1)
  end, "next match", prompt, { "n", "i" })
  map("<Up>", function()
    board.find(-1)
  end, "previous match", prompt, { "n", "i" })

  -- The services: a selection of their own, a whole scope or one service.
  local function step(delta, to_end)
    return function()
      board.step_service(delta, to_end)
    end
  end
  for keys, how in pairs({
    [{ "j", "<Down>", "<C-j>", "<C-e>", "<C-n>", "<Tab>" }] = { step(1), "move down" },
    [{ "k", "<Up>", "<C-k>", "<C-y>", "<C-p>", "<S-Tab>" }] = { step(-1), "move up" },
    [{ "G" }] = { step(1, true), "last row" },
    [{ "gg" }] = { step(-1, true), "first row" },
  }) do
    for _, key in ipairs(keys) do
      map(key, how[1], how[2], services)
    end
  end
  for key, how in pairs({
    q = { "close", "close" },
    ["<Esc>"] = { "close", "close" },
    ["/"] = { "new_search", "new search" },
    i = { "search", "search" },
    ["?"] = { "help", "help" },
    ["<A-m>"] = { "maximize", "maximize" },
    ["<A-p>"] = { "toggle_services", "toggle services" },
  }) do
    local fn = actions.actions[how[1]]
    map(key, function()
      board.run(how[1], fn)
    end, how[2], services)
  end
  for key, binding in pairs(M.merge(actions.default_service_keys, config.service_keys or {})) do
    local fn, err = actions.resolve(binding)
    if fn then
      map(key, function()
        board.run_service(fn)
      end, type(binding) == "string" and binding:gsub("_", " ") or "custom action", services)
    elseif err then
      vim.notify("winter.nvim: " .. err, vim.log.levels.WARN)
    end
  end

  -- The grid's actions, over the defaults.
  for key, binding in pairs(M.merge(actions.default_keys, config.keys or {})) do
    local fn, err = actions.resolve(binding)
    if fn then
      local name = type(binding) == "string" and binding or nil
      local desc = name and name:gsub("_", " ") or "custom action"
      local function run()
        board.run(name, fn)
      end
      map(key, run, desc, grid)
      if key == "<CR>" then
        -- In the box, <CR> goes to the grid, on the best match if there is one;
        -- there, the next <CR> acts on the selection.
        map(key, board.to_grid, "go to the grid", prompt, { "n", "i" })
      elseif not types(key) then
        map(key, run, desc, prompt, { "n", "i" })
      elseif ALSO_IN_BOX[key] then
        map(key, run, desc, prompt)
      end
    elseif err then
      vim.notify("winter.nvim: " .. err, vim.log.levels.WARN)
    end
  end

  for _, buf in ipairs(all) do
    require("winter.ui.keys").isolate(buf)
  end

  vim.api.nvim_buf_create_user_command(grid, "WinterDashboardDiff", function(command)
    local scope, mode = command.fargs[1] or "repo", command.fargs[2] or "branch"
    if scope ~= "repo" and scope ~= "env" then
      return vim.notify("WinterDashboardDiff: scope must be repo or env", vim.log.levels.ERROR)
    end
    require("winter").dashboard_diff({ scope = scope, mode = mode })
  end, {
    nargs = "*",
    desc = "Open diff for dashboard selection: [repo|env] [branch|uncommitted|staged]",
    complete = function(lead, command_line)
      local position = #vim.split(command_line, "%s+") - 1
      local choices = position == 1 and { "repo", "env" }
        or position == 2 and { "branch", "uncommitted", "staged" }
        or {}
      return vim.tbl_filter(function(choice)
        return vim.startswith(choice, lead)
      end, choices)
    end,
  })
end

return M
