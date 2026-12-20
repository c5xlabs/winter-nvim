---@mod winter.worktrees Worktrees picker feature module
---@brief [[
--- Provides the worktrees picker: fuzzy-find any `<env>/<repo>` feature-
--- environment worktree or standalone repository and switch Neovim's working
--- directory into it, preferring a saved session for the target over a bare
--- `:cd`.
---
--- Entry point: `M.open(cfg, opts?)`.
---
--- The list comes from a fast CLI call and shows at once. Git status is fetched
--- alongside it and fills in when ready, drawn with the dashboard's own cells:
---   +N (green)      — N commits ahead of main
---   -N (yellow)     — N commits behind main
---   N files (red)   — N uncommitted changes
---   [+A,-B] (cyan)  — ahead/behind the tracked feature branch
---   [+] (orange)    — local commits with no remote branch yet
---   · (dim)         — clean
--- `<c-s>` hides or shows the status column. The preview shows the branch,
--- changed files and recent commits of the highlighted checkout.
---@brief ]]

local M = {}

local TITLE = "Winter Worktrees"
-- The label the CLI gives the workspace repo itself.
local WORKSPACE_LABEL = "<workspace>"

---@class winter.worktrees.OpenOpts
---@field winter_args? string[] Override the configured global winter_args for this invocation only.

---@class winter.WorktreeItem
---@field kind string "worktree", "standalone" or "workspace"
---@field env string|nil env name (e.g. "alpha"), nil for standalones
---@field repo string|nil repo name (e.g. "winter"), nil for standalones
---@field name string|nil standalone name, nil for worktrees
---@field label string display label used for fuzzy matching (e.g. "alpha/winter")
---@field path string absolute path to the worktree / standalone checkout

---Build the subcommand args that list the worktrees.
---@param global_args? string[] global args the subcommand will follow
---@return string[] subcommand_args
function M.build_subcommand(global_args)
  if require("winter.cli").runs_python(global_args) then
    return { "ws", "worktrees", "--json" }
  end
  return { "workspace", "inspect", "worktrees", "--json" }
end

---Parse the JSON stdout of the worktrees command into a
---WorktreeItem list.
---
--- Pure and synchronously testable: no CLI, no UI, no side effects. The async
--- fetch path and any future sync caller share this helper so JSON shape
--- handling lives in exactly one place.
---
---@param stdout string raw CLI stdout
---@return winter.WorktreeItem[]|nil items, string|nil err
function M.parse_items(stdout)
  stdout = vim.trim(stdout or "")
  if stdout == "" then
    return nil, "winter CLI returned empty output"
  end

  local ok_json, decoded = pcall(vim.json.decode, stdout)
  if not ok_json then
    return nil, ("failed to parse winter CLI JSON: %s"):format(tostring(decoded))
  end

  if type(decoded) ~= "table" then
    return nil, "winter CLI JSON is not an array"
  end

  ---@type winter.WorktreeItem[]
  local items = {}
  for _, entry in ipairs(decoded) do
    if type(entry) == "table" and type(entry.label) == "string" and type(entry.path) == "string" then
      local item = {
        kind = entry.kind or "worktree",
        env = entry.env,
        repo = entry.repo,
        name = entry.name,
        label = entry.label,
        path = entry.path,
      }
      items[#items + 1] = item
    end
  end

  return items, nil
end

---Asynchronously fetch and parse worktree items from the winter CLI.
---
--- Delegates the CLI round-trip to the non-blocking `cli.run_async`, then parses
--- the raw stdout with the pure `parse_items` helper. `on_done` receives
--- `(items, nil)` on success or `(nil, err)` on CLI / parse failure. It runs in
--- the libuv context where `vim.system` fires `on_exit`; callers doing UI work
--- must wrap it in `vim.schedule()`.
---
--- The optional callback-style `runner` is forwarded to `cli.run_async` for
--- tests (see its docstring).
---
---@param root string workspace root
---@param cfg Winter.Config plugin configuration
---@param effective_global_args string[] global args (possibly overridden per-invocation)
---@param on_done fun(items: winter.WorktreeItem[]|nil, err: string|nil)
---@param runner? fun(argv: string[], cwd: string, on_exit: fun(result: {code: integer, stdout: string, stderr: string}))
function M.fetch_async(root, cfg, effective_global_args, on_done, runner)
  local cli = require("winter.cli")
  local subcommand_args = M.build_subcommand(effective_global_args)

  cli.run_async(root, cfg, effective_global_args, subcommand_args, function(result, err)
    if not result then
      on_done(nil, err)
      return
    end
    local items, parse_err = M.parse_items(result.stdout)
    on_done(items, parse_err)
  end, runner)
end

---@class winter.StatusCell
---@field text string
---@field spans table[] list of { col_start, col_end, hl_group }, byte offsets into `text`

---Render the status cell of every checkout in a decoded status document, keyed
---by picker label.
---@param status table decoded `status --json` document
---@return table<string, winter.StatusCell>
function M.build_status_cells(status)
  local dashboard = require("winter.dashboard")
  local cells = {}
  for _, env in ipairs(status.environments or {}) do
    for _, wt in ipairs(env.worktrees or {}) do
      local text, spans = dashboard.render_worktree_cell(wt)
      cells[env.name .. "/" .. wt.repo] = { text = text, spans = spans }
    end
  end
  for _, checkout in ipairs(status.standalones or {}) do
    local text, spans = dashboard.render_checkout_cell(checkout)
    cells[checkout.repo] = { text = text, spans = spans }
  end
  return cells
end

---Render the status cell of the workspace repo itself, which the status
---document does not cover, from `git status --porcelain=v2 --branch` lines.
---@param lines string[]
---@return winter.StatusCell
function M.build_workspace_cell(lines)
  local checkout = { ahead_origin = 0, behind_origin = 0, dirty = 0 }
  for _, line in ipairs(lines) do
    local ahead, behind = line:match("^# branch%.ab %+(%d+) %-(%d+)")
    if ahead then
      checkout.ahead_origin, checkout.behind_origin = tonumber(ahead), tonumber(behind)
    elseif line:sub(1, 1) ~= "#" then
      checkout.dirty = checkout.dirty + 1
    end
  end
  local text, spans = require("winter.dashboard").render_checkout_cell(checkout)
  return { text = text, spans = spans }
end

local CHANGE_HL = { ["?"] = "Comment", A = "Added", D = "Removed", U = "DiagnosticError" }

---Highlight group of a two-letter git status code.
---@param code string
---@return string
local function change_hl(code)
  local kind = code:find("U") and "U" or vim.trim(code):sub(1, 1)
  return CHANGE_HL[kind] or "Changed"
end

---Lay out the preview of one checkout.
---@param path string checkout path
---@param status_lines string[]|nil `git status --short --branch` lines, nil when git failed
---@param log_lines string[]|nil tab-separated hash, age and subject per commit, nil when git failed
---@return winter.Canvas
function M.build_preview(path, status_lines, log_lines)
  local canvas = require("winter.preview").canvas()
  canvas:add({ vim.fn.fnamemodify(path, ":~"), "Directory" })
  if not status_lines then
    canvas:add({ "" })
    canvas:add({ "git status failed here", "DiagnosticError" })
    return canvas
  end

  local changes = {}
  for _, line in ipairs(status_lines) do
    if vim.startswith(line, "## ") then
      canvas:add({ line:sub(4), "Title" })
    else
      changes[#changes + 1] = line
    end
  end

  canvas:add({ "" })
  if #changes == 0 then
    canvas:add({ "No uncommitted changes", "Comment" })
  else
    canvas:add({ ("Uncommitted changes (%d)"):format(#changes), "Title" })
    for _, line in ipairs(changes) do
      local code = line:sub(1, 2)
      canvas:add({ code, change_hl(code) }, { line:sub(3) })
    end
  end

  canvas:add_commits(log_lines)
  return canvas
end

---Read a checkout with git and lay out its preview. `on_done` runs on the main loop.
---@param path string
---@param on_done fun(canvas: winter.Canvas)
function M.load_preview(path, on_done)
  local cli = require("winter.cli")
  local status_lines, log_lines
  local pending = 2
  local function finish()
    pending = pending - 1
    if pending == 0 then
      vim.schedule(function()
        on_done(M.build_preview(path, status_lines, log_lines))
      end)
    end
  end
  cli.run_git_async(path, { "status", "--short", "--branch" }, function(lines)
    status_lines = lines
    finish()
  end)
  cli.run_git_async(path, { "log", "-n", "30", require("winter.preview").LOG_FORMAT }, function(lines)
    log_lines = lines
    finish()
  end)
end

---snacks previewer: branch, uncommitted changes and recent commits.
---@param ctx snacks.picker.preview.ctx
local function preview(ctx)
  local item, view = ctx.item, ctx.preview
  view:reset()
  view:minimal()
  view:set_title(item.winter_label)
  M.load_preview(item.winter_path, function(canvas)
    -- The cursor may have moved on, or the picker closed, while git ran.
    if not ctx.picker.closed and view.item == item and view.win:buf_valid() then
      require("winter.preview").draw(view, canvas)
    end
  end)
end

---Open the winter worktrees picker.
---
--- 1. Discovers the workspace root from the current buffer, then cwd. Notifies
---    and returns if there is none.
--- 2. Checks that the configured winter CLI and snacks.nvim are available.
--- 3. Lists the worktrees and fetches their git status, both asynchronously.
--- 4. Opens a snacks.nvim fuzzy picker; selecting an item calls switch_to.
---
---@param cfg Winter.Config plugin configuration
---@param opts? winter.worktrees.OpenOpts per-invocation overrides
function M.open(cfg, opts)
  opts = opts or {}

  -- -------------------------------------------------------------------------
  -- Workspace root discovery
  -- -------------------------------------------------------------------------
  local workspace = require("winter.workspace")

  local root = workspace.find_root_from_context()
  if not root then
    vim.notify("winter.nvim: not inside a winter workspace", vim.log.levels.WARN)
    return
  end

  -- -------------------------------------------------------------------------
  -- Dependency checks
  -- -------------------------------------------------------------------------
  if vim.fn.executable(cfg.winter_cmd) == 0 then
    vim.notify(
      ("winter.nvim: winter CLI not found on PATH (looked for %q)"):format(cfg.winter_cmd),
      vim.log.levels.ERROR
    )
    return
  end

  -- NOTE: snacks is checked lazily so the plugin can load without snacks
  -- present (e.g. during unit tests that stub package.loaded["snacks"]).
  local ok_snacks, Snacks = pcall(require, "snacks")
  if not ok_snacks or type(Snacks) ~= "table" or not Snacks.picker then
    vim.notify("winter.nvim: snacks.nvim is required (folke/snacks.nvim)", vim.log.levels.ERROR)
    return
  end

  local effective_global_args = opts.winter_args or cfg.winter_args or {}

  require("winter.dashboard").setup_highlights()

  local show_status = true
  ---@type table<string, winter.StatusCell>
  local status_cells = {}

  ---@param entry winter.WorktreeItem
  ---@return snacks.picker.finder.Item
  local function make_picker_item(entry)
    return {
      text = entry.label,
      -- Carry the full record through so confirm and format can act on it.
      winter_label = entry.label,
      winter_path = entry.path,
      winter_kind = entry.kind,
    }
  end

  -- -------------------------------------------------------------------------
  -- Columnar formatting: label · status, laid out as two columns so rows line
  -- up like a table. The label is padded to the widest label (computed per fetch
  -- by the finder and held in this upvalue) so the status indicators all start
  -- at the same x instead of trailing each variable-length label. The absolute
  -- path is intentionally not shown — the label already identifies the worktree,
  -- and the path is just noise.
  -- -------------------------------------------------------------------------
  local max_label_width = 0

  ---Pad `text` with trailing spaces to `width` display columns (no-op if wider).
  ---@param text string
  ---@param width integer
  ---@return string
  local function pad_right(text, width)
    local tw = vim.api.nvim_strwidth(text)
    return tw < width and (text .. (" "):rep(width - tw)) or text
  end

  ---@param item snacks.picker.Item
  ---@param _picker snacks.Picker
  ---@return snacks.picker.Highlight[]
  local function format_item(item, _picker)
    local label = item.winter_label or item.text or ""
    local cell = show_status and status_cells[label]
    if not cell then
      return { { label, "SnacksPickerFile" } }
    end
    ---@type snacks.picker.Highlight[]
    local ret = { { pad_right(label, max_label_width), "SnacksPickerFile" }, { "  " } }
    vim.list_extend(ret, require("winter.preview").cell_segments(cell))
    return ret
  end

  local session = require("winter.session")

  -- -------------------------------------------------------------------------
  -- Native async snacks finder
  -- -------------------------------------------------------------------------
  -- Instead of a static `items` array, the picker is driven by a finder
  -- function that runs the winter CLI off the UI thread and feeds items to the
  -- picker via snacks' callback contract. The picker window opens immediately
  -- with a loading indicator and populates when the CLI returns — the editor is
  -- never frozen.
  --
  -- The finder runs inside a snacks coroutine (`ctx.async`). We launch the CLI
  -- via the callback-based `fetch_async`, then suspend the coroutine until the
  -- CLI's `on_exit` resumes it. Delegating to snacks gives us cancellation
  -- for free: when the picker closes it aborts the coroutine at the suspend
  -- point, so nothing below runs on a closed picker.

  ---@param _finder_opts snacks.picker.Config
  ---@param ctx snacks.picker.finder.ctx
  local function finder(_finder_opts, ctx)
    ---@param cb async fun(item: snacks.picker.finder.Item)
    return function(cb)
      local fetched, fetch_err
      M.fetch_async(root, cfg, effective_global_args, function(items, err)
        fetched, fetch_err = items, err
        -- on_exit fires in a libuv fast-event context; hop to the main loop
        -- before resuming the snacks coroutine.
        vim.schedule(function()
          ctx.async:resume()
        end)
      end)
      -- Suspend until the CLI callback resumes us.
      ctx.async:suspend()

      if fetch_err then
        vim.schedule(function()
          vim.notify(("winter.nvim: %s"):format(fetch_err), vim.log.levels.ERROR)
        end)
        return
      end
      if not fetched or #fetched == 0 then
        vim.schedule(function()
          vim.notify("winter.nvim: no winter repos found", vim.log.levels.WARN)
        end)
        return
      end
      -- Size the label column from the full result set before feeding items, so
      -- format_item (which reads this upvalue at render time) can pad to it and
      -- the status indicators line up. nvim_strwidth is main-loop-only, but snacks
      -- resumes this coroutine from a libuv fast-event context (its async executor
      -- is a uv check handle), so hop to the main thread to measure widths.
      max_label_width = ctx.async:schedule(function()
        local width = 0
        for _, entry in ipairs(fetched) do
          width = math.max(width, vim.api.nvim_strwidth(entry.label or ""))
        end
        return width
      end)

      for _, entry in ipairs(fetched) do
        cb(make_picker_item(entry))
      end
    end
  end

  local picker_opts = {
    title = TITLE .. " — loading status…",
    finder = finder,
    format = format_item,
    preview = preview,
    -- Show the picker window immediately rather than waiting for results.
    -- snacks defaults `show_delay` to 5000ms: while a finder is running with no
    -- results yet, it withholds the window for up to that long — which, with our
    -- async CLI finder, means the picker would not appear until the CLI returns
    -- (~1s), defeating the point of the async refactor. With 0 the window opens
    -- right away in a loading state and fills in when the finder yields items.
    show_delay = 0,
    confirm = function(picker, item)
      picker:close()
      if item then
        vim.schedule(function()
          session.switch_to(item.winter_path, item.winter_label, {
            use_sessions = cfg.use_sessions,
            create_sessions = cfg.create_sessions,
            session_dir = cfg.session_dir,
            cd_command = cfg.cd_command,
          })
        end)
      end
    end,
    -- <c-s>: hide or show the status column, from the input or the list.
    actions = {
      winter_toggle_status = function(picker)
        show_status = not show_status
        picker.list:update({ force = true })
      end,
    },
    win = {
      input = {
        keys = {
          ["<c-s>"] = { "winter_toggle_status", mode = { "i", "n" }, desc = "Toggle git status" },
        },
      },
    },
  }

  -- Pass through optional user picker config.
  if cfg.picker and cfg.picker.layout then
    picker_opts.layout = cfg.picker.layout
  end

  -- Use Snacks.picker.pick() — the canonical entry point for custom pickers.
  local picker = Snacks.picker.pick(picker_opts)
  if not picker then
    return
  end

  -- -------------------------------------------------------------------------
  -- Git status, filled in behind the list
  -- -------------------------------------------------------------------------
  local pending = 2
  ---@param cells table<string, winter.StatusCell>|nil
  ---@param err string|nil
  local function deliver(cells, err)
    pending = pending - 1
    if picker.closed then
      return
    end
    if err then
      vim.notify(("winter.nvim: git status unavailable: %s"):format(err), vim.log.levels.WARN)
    end
    for label, cell in pairs(cells or {}) do
      status_cells[label] = cell
    end
    if pending == 0 then
      picker.title = TITLE
      picker:update_titles()
    end
    picker.list:update({ force = true })
  end

  local cli = require("winter.cli")
  cli.run_status_async(root, cfg, effective_global_args, function(result, err)
    vim.schedule(function()
      local status
      if result then
        status, err = require("winter.dashboard").parse_status(result.stdout)
      end
      deliver(status and M.build_status_cells(status), err)
    end)
  end)
  cli.run_git_async(root, { "status", "--porcelain=v2", "--branch" }, function(lines)
    vim.schedule(function()
      deliver(lines and { [WORKSPACE_LABEL] = M.build_workspace_cell(lines) })
    end)
  end)
end

return M
