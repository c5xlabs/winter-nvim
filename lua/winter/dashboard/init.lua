---@mod winter.dashboard The workspace status dashboard
---@brief [[
--- Three panes: a search box, the status grid and the states of the services. They
--- float together over the editor, or fill a tab of their own with
--- `dashboard.position = "tab"`. The grid's buffer, `winter://dashboard`, is kept
--- between uses, so reopening shows the last state at once while a refresh runs.
---
--- The dashboard is given its collaborators (see `winter.DashboardDeps`) by the
--- composition root in `winter`; it starts no process of its own.
---
--- User autocmd events:
---   WinterDashboardOpened            data = { buf }
---   WinterDashboardRefreshed         data = { buf }, after each status read is drawn
---   WinterDashboardSelectionChanged  data = { buf, selection }, when the selection
---                                    moves to something else
---@brief ]]

local actions = require("winter.dashboard.actions")
local cursor = require("winter.ui.cursor")
local grid = require("winter.dashboard.grid")
local navigation = require("winter.dashboard.navigation")
local paint = require("winter.dashboard.paint")
local search = require("winter.dashboard.search")
local services = require("winter.dashboard.services")
local sources = require("winter.dashboard.sources")
local view = require("winter.dashboard.view")

local M = {}

local BUF_NAME = "winter://dashboard"

-- Autocmds that live as long as the dashboard is open.
local GROUP = vim.api.nvim_create_augroup("winter_dashboard", { clear = true })

---@class winter.DashboardDeps The dashboard's collaborators.
---@field config Winter.Config
---@field cli winter.Cli
---@field git winter.Git
---@field find_root fun(): string|nil the workspace of the editor's context
---@field switch_to fun(path: string, label: string, workspace_root: string) change directory, restoring a session
---@field diff fun(opts: table) open a diff of an environment
---@field diff_checkout fun(path: string, label: string, mode: string, base: string)
---@field pick fun(source: string, opts: table) open a snacks picker
---@field tui fun(on_quit: fun()) open winter's own dashboard

---What is kept between uses.
local kept = {
  buf = nil, ---@type integer|nil
  history = search.history(),
}

---@class winter.DashState What one workspace's dashboard knows; reset when the workspace changes.
---@field root string
---@field status table|nil
---@field extra winter.DashExtra
---@field paths table<string, string>
---@field cells winter.DashCell[]
---@field selected winter.DashCell|nil
---@field query string
---@field matches winter.DashMatches
---@field jump_pending boolean a search was typed before the grid was there
---@field scopes winter.ServiceScope[]|nil
---@field services_raw string|nil
---@field services_err string|nil
---@field service_lines winter.ServiceLine[]
---@field service_target winter.ServiceTarget|nil
---@field reading { status?: winter.DashView, services?: winter.DashView } the opening whose read is on its way, so as not to start another

---@param root string
---@return winter.DashState
local function fresh_state(root)
  return {
    root = root,
    extra = {},
    paths = {},
    cells = {},
    query = "",
    matches = { list = {} },
    jump_pending = false,
    service_lines = {},
    reading = {},
  }
end

---@type winter.DashState|nil
local state = nil
---@type winter.DashboardDeps|nil
local deps = nil
---@type winter.DashView|nil
local win = nil
local timers = {} ---@type uv.uv_timer_t[]

-- ---------------------------------------------------------------------------
-- What is selected
-- ---------------------------------------------------------------------------

---The directory of a cell's checkout or environment.
---@param cell winter.DashCell
---@return string|nil
local function path_of(cell)
  local label = navigation.label(cell)
  -- Standalones live wherever the config puts them, so the CLI tells.
  if cell.kind == "standalone" then
    return state.paths[label]
  end
  return state.root .. "/" .. label
end

---What the grid has selected, or nil before the first render.
---@param buf? integer the dashboard's buffer; another one has no selection
---@return winter.Selection|nil
function M.get_selection(buf)
  local cell = state and state.selected
  if not cell or (buf and buf ~= kept.buf) then
    return nil
  end
  return { kind = cell.kind, env = cell.env, repo = cell.repo, label = navigation.label(cell), path = path_of(cell) }
end

---The cells of the last render.
---@return winter.DashCell[]
function M.get_cells()
  return state and state.cells or {}
end

---Whether the dashboard is open.
---@return boolean
function M.is_open()
  return win ~= nil
end

-- ---------------------------------------------------------------------------
-- Drawing
-- ---------------------------------------------------------------------------

local function draw_count()
  if win and vim.api.nvim_buf_is_valid(win.prompt_buf) then
    local shown = search.is_blank(state.query) and #state.cells or #state.matches.list
    paint.count(win.prompt_buf, shown, #state.cells)
  end
end

---Draw the services. Until the pane has the keyboard, its selection follows the
--- environment selected in the grid.
local function draw_services()
  if not win or not vim.api.nvim_win_is_valid(win.services) then
    return
  end
  local focused = vim.api.nvim_get_current_win() == win.services
  if not focused and state.selected and state.selected.env then
    state.service_target = { env = state.selected.env }
  end
  local order = vim.tbl_map(function(env)
    return env.name
  end, state.status and state.status.environments or {})
  local lines, selected = paint.services(win.services, win.services_buf, {
    scopes = state.scopes,
    err = state.services_err,
    order = order,
    target = state.service_target,
    focused = focused,
  })
  state.service_lines = lines
  state.service_target = selected and { env = selected.env, service = selected.service } or state.service_target
end

---Select a cell: mark it, tell listeners, and bring its services into view.
---@param cell winter.DashCell|nil
---@param redraw? boolean the buffer was rewritten: mark even the same cell again
local function select(cell, redraw)
  if not cell then
    return
  end
  local changed = not navigation.same(cell, state.selected)
  local env_changed = not state.selected or cell.env ~= state.selected.env
  state.selected = cell
  if not changed and not redraw then
    return
  end
  paint.selection(kept.buf, cell)
  draw_count()
  if env_changed then
    draw_services()
  end
  if changed then
    vim.api.nvim_exec_autocmds("User", {
      pattern = "WinterDashboardSelectionChanged",
      data = { buf = kept.buf, selection = M.get_selection() },
    })
  end
end

---Put the grid's cursor on a cell, and select it.
---@param cell winter.DashCell|nil
---@param redraw? boolean
local function go_to(cell, redraw)
  if not cell then
    return
  end
  for _, window in ipairs(vim.fn.win_findbuf(kept.buf)) do
    pcall(vim.api.nvim_win_set_cursor, window, { cell.row + 1, cell.col_start })
  end
  select(cell, redraw)
end

local function update_matches()
  state.matches = search.match(state.query, state.cells)
  paint.matches(kept.buf, state.matches.list)
end

---Draw the grid of the last status again, at the size of its window.
local function render()
  if not state or not state.status or not kept.buf or not vim.api.nvim_buf_is_valid(kept.buf) then
    return
  end
  local window = win and vim.api.nvim_win_is_valid(win.grid) and win.grid
  state.extra.width = window and vim.api.nvim_win_get_width(window) or nil
  state.extra.height = window and vim.api.nvim_win_get_height(window) or nil
  local laid = grid.build(state.status, state.extra, deps.config.dashboard.columns)
  state.cells = laid.cells
  paint.grid(kept.buf, laid)

  -- Stay on the same thing; when it is gone, on whatever took its place.
  local target = navigation.find(laid.cells, state.selected)
  if not target and state.selected then
    target = navigation.at(laid.cells, state.selected.row, state.selected.col_start)
  end
  update_matches()
  -- A search typed before the grid was there takes the selection to its best match,
  -- once. Later redraws keep wherever the selection has moved since.
  if state.jump_pending and state.matches.best then
    target = state.matches.best
  end
  state.jump_pending = false
  local first_worktree = vim.iter(laid.cells):find(function(cell)
    return cell.kind == "worktree"
  end)
  go_to(target or first_worktree or laid.cells[1], true)
end

-- ---------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------

local function notify(message, level)
  vim.notify("winter.dashboard: " .. message, level)
end

---Read where the standalones are, their latest commits and the workspace repo.
local function read_surroundings()
  local opened, root = win, state.root
  sources.surroundings(deps, root, state.status, function(found)
    if win ~= opened or not state or root ~= state.root then
      return
    end
    state.paths = found.paths
    state.extra.commits, state.extra.workspace = found.commits, found.workspace
    render()
  end)
end

---Read the services; redraw only when they changed.
---Start a read for this opening of the dashboard, unless one is on its way. The read
--- belongs to the opening: one that never answers holds up only that opening, and an
--- answer after the dashboard closed, or moved to another workspace, is dropped.
---@param kind "status"|"services"
---@param read fun(root: string, done: fun(): boolean) `done` says whether to use the answer
local function start_read(kind, read)
  if not win or not state or state.reading[kind] == win then
    return
  end
  local opened, reading = win, state
  reading.reading[kind] = opened
  read(reading.root, function()
    if reading.reading[kind] == opened then
      reading.reading[kind] = nil
    end
    return win == opened and state == reading and vim.api.nvim_buf_is_valid(kept.buf)
  end)
end

---Read the services; redraw only when they changed.
local function read_services()
  start_read("services", function(root, done)
    deps.cli:services(root, function(scopes, err, raw)
      if not done() or (raw and raw == state.services_raw) then
        return
      end
      state.scopes, state.services_err, state.services_raw = scopes, err, raw
      state.extra.badges = scopes and services.badges(scopes) or {}
      draw_services()
      render()
    end)
  end)
end

---Read the status and draw it. Skipped while the dashboard is closed, or a read is
--- already on its way.
function M.refresh()
  if not kept.buf or not vim.api.nvim_buf_is_valid(kept.buf) then
    return
  end
  start_read("status", function(root, done)
    deps.cli:status(root, function(status, err)
      if not done() then
        return
      end
      if not status then
        return notify(err or "no status", vim.log.levels.ERROR)
      end
      state.status = status
      require("winter.ui.highlights").setup(deps.config.dashboard)
      render()
      read_surroundings()
      vim.api.nvim_exec_autocmds("User", { pattern = "WinterDashboardRefreshed", data = { buf = kept.buf } })
    end)
  end)
end

-- ---------------------------------------------------------------------------
-- What the keys do
-- ---------------------------------------------------------------------------

---@class winter.DashBoard The operations the keys of the dashboard reach.
local board = {}

---Take what was typed in the search box, if that is new. Neovim reports changes
--- only once it has caught up with the keyboard, so keys pressed there call this
--- first: otherwise a quick <CR> would act on the selection before the search.
function board.take_query()
  local lines = vim.api.nvim_buf_get_lines(win.prompt_buf, 0, -1, false)
  local query, joined = search.query_of(lines)
  if joined then
    vim.api.nvim_buf_set_lines(win.prompt_buf, 0, -1, false, { query })
  end
  if query == state.query then
    return
  end
  state.query = query
  update_matches()
  state.jump_pending = #state.cells == 0 and not search.is_blank(query)
  go_to(state.matches.best)
  draw_count()
end

---Move to the neighbouring cell, as many times as the count says.
---@param dir "h"|"j"|"k"|"l"
function board.move(dir)
  for _ = 1, vim.v.count1 do
    go_to(state.selected and navigation.step(state.cells, state.selected, dir))
  end
end

---Several rows down or up, in the selection's column.
---@param direction integer
---@param distance "one"|"half"|"all"
function board.rows(direction, distance)
  if not state.selected then
    return
  end
  local count = distance == "one" and vim.v.count1
    or distance == "half" and math.floor(vim.api.nvim_win_get_height(win.grid) / 2)
    or #state.cells
  go_to(navigation.rows(state.cells, state.selected, direction * count))
end

---The next or previous match, around.
---@param delta integer
function board.find(delta)
  go_to(navigation.cycle(state.matches.list, state.selected, delta))
end

---The next or previous match; without a search, the next or previous row.
---@param delta integer
function board.advance(delta)
  if search.is_blank(state.query) then
    go_to(state.selected and navigation.step(state.cells, state.selected, delta > 0 and "j" or "k"))
  else
    board.find(delta)
  end
end

---To the search box, typing.
---@param fresh? boolean clear the search first
function board.search(fresh)
  if fresh then
    vim.api.nvim_buf_set_lines(win.prompt_buf, 0, -1, false, { "" })
    board.take_query()
  end
  win:enter("prompt")
  vim.cmd.startinsert({ bang = true })
end

function board.to_grid()
  vim.cmd.stopinsert()
  win:enter("grid")
end

---Put an older or newer search in the box.
---@param delta integer
function board.history(delta)
  local query = kept.history:recall(delta)
  vim.api.nvim_buf_set_lines(win.prompt_buf, 0, -1, false, { query })
  vim.api.nvim_win_set_cursor(win.prompt, { 1, #query })
  board.take_query()
end

---Scroll the services by half their height, from any pane.
---@param direction integer
function board.scroll_services(direction)
  vim.api.nvim_win_call(win.services, function()
    vim.cmd.normal({ vim.keycode(direction > 0 and "<C-d>" or "<C-u>"), bang = true })
  end)
end

function board.maximize()
  if win:toggle_maximized() then
    render()
  end
end

function board.toggle_services()
  if win:toggle_services() then
    render()
  end
end

function board.help()
  require("winter.ui.help").toggle(vim.wo[win.grid].winhighlight)
end

function board.cycle()
  win:cycle()
end

---@param dir "h"|"j"|"k"|"l"
function board.go(dir)
  win:go(dir)
end

---Select another line among the services.
---@param delta integer
---@param to_end? boolean
function board.step_service(delta, to_end)
  local line = services.step(state.service_lines, state.service_target, delta * vim.v.count1, to_end)
  if line then
    state.service_target = { env = line.env, service = line.service }
    draw_services()
  end
end

---Select the service line under the cursor, after a click.
function board.click_service()
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  for _, line in ipairs(state.service_lines) do
    if line.line == row and not services.same(line, state.service_target) then
      state.service_target = { env = line.env, service = line.service }
      return draw_services()
    end
  end
end

---Start, stop or restart services, and say how it went.
---@param verb "up"|"down"|"restart"
---@param target winter.ServiceTarget
function board.service(verb, target)
  local pattern = services.pattern(target)
  local words = services.VERBS[verb]
  local title = { title = "winter services" }
  vim.notify(("%s %s…"):format(words[1], pattern), vim.log.levels.INFO, title)
  deps.cli:service(state.root, verb, pattern, function(err)
    if err then
      vim.notify(("%s %s failed: %s"):format(words[1], pattern, err), vim.log.levels.WARN, title)
    else
      vim.notify(("%s %s"):format(words[2], pattern), vim.log.levels.INFO, title)
    end
    read_services()
  end)
end

---What an action may reach.
---@return winter.ActionContext
function board.context()
  return {
    cfg = deps.config,
    root = state.root,
    status = state.status,
    close = M.close,
    refresh = function()
      M.refresh()
      read_services()
    end,
    find = board.find,
    advance = board.advance,
    search = board.search,
    rows = board.rows,
    scroll_services = board.scroll_services,
    maximize = board.maximize,
    toggle_services = board.toggle_services,
    history = board.history,
    help = board.help,
    switch_to = function(path, label)
      deps.switch_to(path, label, state.root)
    end,
    diff = deps.diff,
    diff_checkout = deps.diff_checkout,
    pick = deps.pick,
    tui = function()
      local reopen = deps
      M.close()
      deps.tui(function()
        M.open(reopen)
      end)
    end,
    service = board.service,
  }
end

---Run a grid action on the selection.
---@param name string|nil the action's name, when it has one
---@param fn fun(sel: winter.Selection, ctx: winter.ActionContext)
function board.run(name, fn)
  local selection = M.get_selection()
  if selection or (name and not actions.on_selection[name]) then
    fn(selection, board.context())
  end
end

---Diff the selection with what the dashboard has on screen.
---@param opts? { scope?: "repo"|"env", mode?: "branch"|"uncommitted"|"staged" }
---@return boolean diffed false with nothing selected
function M.diff_selection(opts)
  opts = opts or {}
  if not win or not M.get_selection() then
    return false
  end
  board.run(nil, actions.diff((opts.scope or "repo") == "env", opts.mode or "branch"))
  return true
end

---Run a services action on the selected scope or service.
---@param fn fun(target: winter.ServiceTarget, ctx: winter.ActionContext)
function board.run_service(fn)
  if state.service_target then
    fn(vim.deepcopy(state.service_target), board.context())
  end
end

-- ---------------------------------------------------------------------------
-- Open and close
-- ---------------------------------------------------------------------------

---The grid's buffer, made again when it is gone.
---@return integer
local function grid_buffer()
  if kept.buf and vim.api.nvim_buf_is_valid(kept.buf) then
    return kept.buf
  end
  local buf = vim.api.nvim_create_buf(false, true)
  if not pcall(vim.api.nvim_buf_set_name, buf, BUF_NAME) then
    pcall(vim.api.nvim_buf_set_name, buf, BUF_NAME .. "#" .. buf)
  end
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].modifiable = false
  vim.bo[buf].swapfile = false
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].filetype = "winter_dashboard"
  kept.buf = buf
  return buf
end

---Run `fn` on the main loop every `interval` milliseconds until the close.
---@param interval integer
---@param fn fun()
local function every(interval, fn)
  local timer = vim.uv.new_timer()
  if timer then
    timers[#timers + 1] = timer
    timer:start(interval, interval, vim.schedule_wrap(fn))
  end
end

---Tie the windows together and follow the selection.
local function watch()
  local opened = win
  local function on(event, buffer, callback)
    vim.api.nvim_create_autocmd(event, { group = GROUP, buffer = buffer, callback = callback })
  end
  local function still_open()
    return win == opened
  end
  for _, buf in ipairs(opened:buffers()) do
    -- Closing a pane, or opening a file in one, ends the dashboard.
    on("BufWinLeave", buf, function()
      vim.schedule(function()
        if still_open() then
          M.close()
        end
      end)
    end)
  end
  vim.api.nvim_create_autocmd("WinEnter", {
    group = GROUP,
    callback = function()
      if still_open() then
        opened:draw_focus()
      end
      -- Going to a window behind the float leaves the dashboard, as it does a picker.
      vim.schedule(function()
        if still_open() and opened:is_behind(vim.api.nvim_get_current_win()) then
          M.close()
        end
      end)
    end,
  })
  if opened.float then
    vim.api.nvim_create_autocmd("VimResized", {
      group = GROUP,
      callback = function()
        opened:place()
        render()
      end,
    })
  end

  -- The selection is the cursor of the grid and of the services.
  on("CursorMoved", opened.grid_buf, function()
    local position = vim.api.nvim_win_get_cursor(0)
    select(navigation.at(state.cells, position[1] - 1, position[2]))
  end)
  -- Whether the window the keyboard left was one of the panes.
  local from_pane = true
  vim.api.nvim_create_autocmd("WinLeave", {
    group = GROUP,
    callback = function()
      from_pane = still_open() and opened:pane_of(vim.api.nvim_get_current_win()) ~= nil
    end,
  })
  on("BufEnter", opened.grid_buf, function()
    cursor.hide(true)
    -- Back from a diff or another tab, things have probably changed; from another pane,
    -- nothing has.
    if not from_pane then
      M.refresh()
    end
  end)
  on("BufLeave", opened.grid_buf, function()
    cursor.hide(false)
  end)
  -- Insert mode ends once the grid has the keyboard, and steps the cursor left there,
  -- which can be another cell.
  on("InsertLeave", opened.grid_buf, function()
    local position = vim.api.nvim_win_get_cursor(0)
    pcall(vim.api.nvim_win_set_cursor, 0, { position[1], position[2] + 1 })
  end)
  on("BufEnter", opened.services_buf, function()
    cursor.hide(true)
    draw_services()
  end)
  on("BufLeave", opened.services_buf, function()
    cursor.hide(false)
    vim.schedule(draw_services)
  end)
  on("CursorMoved", opened.services_buf, board.click_service)

  on({ "TextChanged", "TextChangedI", "InsertLeave" }, opened.prompt_buf, board.take_query)
  on("BufEnter", opened.prompt_buf, function()
    vim.cmd.startinsert({ bang = true })
  end)
  on("BufLeave", opened.prompt_buf, function()
    vim.cmd.stopinsert()
  end)
  -- <C-c> closes from insert mode, as in the pickers. Neovim may take it as an
  -- interrupt before any mapping, but it is the one way out that skips InsertLeave.
  local left = false
  on("InsertEnter", opened.prompt_buf, function()
    left = false
  end)
  on("InsertLeave", opened.prompt_buf, function()
    left = true
  end)
  vim.api.nvim_create_autocmd("ModeChanged", {
    group = GROUP,
    pattern = "i*:n",
    callback = function()
      vim.schedule(function()
        if still_open() and not left and opened:current() == "prompt" and vim.fn.mode() == "n" then
          M.close()
        end
      end)
    end,
  })
end

---Close the dashboard and everything that lives with it. The grid's buffer stays.
function M.close()
  pcall(vim.api.nvim_clear_autocmds, { group = GROUP })
  cursor.hide(false)
  require("winter.ui.help").close()
  for _, timer in ipairs(timers) do
    timer:stop()
    timer:close()
  end
  timers = {}
  local closing = win
  win = nil
  if not closing then
    return
  end
  kept.history:push(state.query)
  closing:close()
end

---Toggle the dashboard: open it, go back to it from another tab, or close it when
--- it is in front.
---@param given winter.DashboardDeps
function M.open(given)
  if win and vim.api.nvim_get_current_tabpage() == win.tab then
    return M.close()
  end
  local root = given.find_root()
  if win then
    if not root or root == state.root then
      vim.api.nvim_set_current_tabpage(win.tab)
      return win:enter("grid")
    end
    M.close()
  end
  if not root then
    return vim.notify("winter.nvim: not inside a winter workspace", vim.log.levels.WARN)
  end

  deps = given
  local config = deps.config.dashboard
  local buf = grid_buffer()
  if not state or root ~= state.root then
    state = fresh_state(root)
    paint.message(buf, "Reading status…")
  end
  state.query, state.matches = "", { list = {} }
  require("winter.ui.highlights").setup(config)
  win = view.open(buf, {
    float = config.position ~= "tab",
    size = config.size,
    services_width = config.services.width,
    beside_from = config.services.beside_from,
    title = config.title,
  })
  require("winter.dashboard.keymaps").install(win, board, config)
  watch()
  win:draw_focus()
  draw_count()
  draw_services()
  render()
  -- For getting around, not for finding: the grid has the keyboard; / starts a search.
  win:enter("grid")

  every(config.refresh.status, M.refresh)
  every(config.refresh.services, read_services)
  M.refresh()
  read_services()
  vim.api.nvim_exec_autocmds("User", { pattern = "WinterDashboardOpened", data = { buf = buf } })
end

return M
