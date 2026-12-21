---@class Winter.Config
---@field picker Winter.PickerConfig Configuration for the snacks.nvim picker
---@field winter_cmd string The winter CLI command to invoke (default: "winter")
---@field winter_args string[] Global args inserted after winter_cmd and before the subcommand on every invocation (default: {}). Documented use: pass { "--winter=/abs/path/to/winter-source" } to run a specific winter-cli source tree. NOTE: --winter=PATH must be the first argument after the executable; the plugin guarantees ordering.
---@field keymaps Winter.KeymapConfig Optional keymaps registered by setup()
---@field use_sessions boolean Load / create Neovim sessions on directory switch (default: true)
---@field create_sessions boolean Save a Neovim session on switch so future visits restore your layout. When false (default), winter only LOADS sessions that already exist and otherwise just :cd's.
---@field session_dir string Directory where session files are stored
---@field cd_command string Vim cd command scope: "cd" | "tcd" | "lcd" (default: "cd")
---@field diff Winter.DiffConfig Cross-repo feature diff viewer (see winter.diff)
---@field dashboard Winter.DashboardConfig Dashboard window layout (see winter.dashboard)
---@field workspaces Winter.WorkspacesConfig Where :WinterWorkspaces looks (see winter.pickers.workspaces)

---@class Winter.WorkspacesConfig
---@field dirs string[] Directories to search (default: { "~" })
---@field depth integer How many levels below each directory a workspace may sit (default: 4)

---@class Winter.DashboardConfig
---@field position "float"|"tab" Float over the editor, or fill a tab (default: "float")
---@field size { width: number, height: number } Size of the float: fractions of the editor, or cells when above 1 (default: 0.9 each)
---@field title string Title of the float (default: "Winter Dashboard")
---@field keys? table<string, string|false|fun(sel: winter.Selection, ctx: winter.ActionContext)> Keys of the grid to change: an action name from winter.dashboard.actions, a function, or false
---@field service_keys? table<string, string|false|fun(target: winter.ServiceTarget, ctx: winter.ActionContext)> The same for the services pane
---@field refresh { status: integer, services: integer } How often to read the status and the services, in milliseconds (default: 30000 and 5000, as winter's own dashboard)
---@field columns winter.DashColumns Comfortable widths of the grid's columns (default: 42 for repo names, 22 for the others)
---@field services { width: integer, beside_from: integer } Width of the services pane, and the editor width from which it goes beside the grid rather than below (default: 50 and 120)
---@field inactive_shade { dark: number, light: number } How much darker the panes without the keyboard are, on a dark and on a light background (default: 0.66 and 0.92)

---@class Winter.PickerConfig
---@field layout? string snacks.nvim layout name (e.g. "default", "ivy", "telescope")

---@class Winter.DiffConfig
---@field mode string Default mode for :WinterDiff: "branch" | "uncommitted" | "staged" (default: "branch"). staged routes to the uncommitted explorer (codediff has no pure staged-only multi-repo API); the explorer shows a "Staged Changes" group within the view.
---@field layout? string Optional codediff layout override: "inline" | "side-by-side". nil uses codediff's default.

---@class Winter.KeymapConfig
---@field open? string If set, maps this key to :WinterWorktrees in normal mode (e.g. "<leader>fw")

local M = {}

---@type Winter.Config
M.defaults = {
  picker = {
    layout = nil,
  },
  winter_cmd = "winter",
  winter_args = {},
  keymaps = {
    open = nil,
  },
  use_sessions = true,
  create_sessions = false,
  session_dir = vim.fn.stdpath("state") .. "/winter-nvim/sessions",
  cd_command = "cd",
  diff = {
    mode = "branch",
    layout = nil,
  },
  dashboard = {
    position = "float",
    size = { width = 0.9, height = 0.9 },
    title = "Winter Dashboard",
    refresh = { status = 30000, services = 5000 },
    columns = { repo = 42, other = 22 },
    services = { width = 50, beside_from = 120 },
    inactive_shade = { dark = 0.66, light = 0.92 },
  },
  workspaces = {
    dirs = { "~" },
    depth = 4,
  },
}

---Validate user-supplied options and raise errors for invalid values.
---@param opts Winter.Config
function M.validate(opts)
  -- Dispatch helper: use the per-field form on Neovim >= 0.11 (silences the
  -- 0.11 deprecation warning on the table form) and fall back to the table
  -- form on 0.10, where the per-field signature does not exist.
  local _has_new_validate = vim.fn.has("nvim-0.11") == 1
  local function _validate(name, value, vtype, optional)
    if _has_new_validate then
      vim.validate(name, value, vtype, optional)
    else
      vim.validate({ [name] = { value, vtype, optional } })
    end
  end

  _validate("picker", opts.picker, "table", true)
  _validate("winter_cmd", opts.winter_cmd, "string", true)
  _validate("winter_args", opts.winter_args, "table", true)
  _validate("keymaps", opts.keymaps, "table", true)
  _validate("use_sessions", opts.use_sessions, "boolean", true)
  _validate("create_sessions", opts.create_sessions, "boolean", true)
  _validate("session_dir", opts.session_dir, "string", true)
  _validate("cd_command", opts.cd_command, "string", true)
  _validate("diff", opts.diff, "table", true)

  if opts.diff then
    _validate("diff.mode", opts.diff.mode, "string", true)
    _validate("diff.layout", opts.diff.layout, "string", true)

    if opts.diff.mode ~= nil then
      local valid = { branch = true, uncommitted = true, staged = true }
      if not valid[opts.diff.mode] then
        error(("winter.nvim: diff.mode must be one of branch|uncommitted|staged, got %q"):format(opts.diff.mode), 2)
      end
    end

    if opts.diff.layout ~= nil then
      local valid_layouts = { inline = true, ["side-by-side"] = true }
      if not valid_layouts[opts.diff.layout] then
        error(("winter.nvim: diff.layout must be one of inline|side-by-side, got %q"):format(opts.diff.layout), 2)
      end
    end
  end

  if opts.winter_args ~= nil then
    for i, v in ipairs(opts.winter_args) do
      if type(v) ~= "string" then
        error(("winter.nvim: winter_args[%d] must be a string, got %s"):format(i, type(v)), 2)
      end
    end
  end

  if opts.picker then
    _validate("picker.layout", opts.picker.layout, "string", true)
  end

  if opts.keymaps then
    _validate("keymaps.open", opts.keymaps.open, "string", true)
  end

  _validate("workspaces", opts.workspaces, "table", true)
  if opts.workspaces then
    _validate("workspaces.dirs", opts.workspaces.dirs, "table", true)
    _validate("workspaces.depth", opts.workspaces.depth, "number", true)
  end

  _validate("dashboard", opts.dashboard, "table", true)

  if opts.dashboard then
    local d = opts.dashboard
    _validate("dashboard.keys", d.keys, "table", true)
    _validate("dashboard.service_keys", d.service_keys, "table", true)
    _validate("dashboard.title", d.title, "string", true)
    for _, group in ipairs({ "refresh", "columns", "services", "inactive_shade" }) do
      _validate("dashboard." .. group, d[group], "table", true)
      for name, value in pairs(d[group] or {}) do
        if type(value) ~= "number" or value <= 0 then
          error(("winter.nvim: dashboard.%s.%s must be a positive number"):format(group, name), 2)
        end
        -- A shade scales a color toward black: above 1 it is no color at all.
        if group == "inactive_shade" and value > 1 then
          error(("winter.nvim: dashboard.inactive_shade.%s must be at most 1"):format(name), 2)
        end
      end
    end
    _validate("dashboard.position", d.position, "string", true)
    if d.position ~= nil and d.position ~= "float" and d.position ~= "tab" then
      error(("winter.nvim: dashboard.position must be float or tab, got %q"):format(d.position), 2)
    end
    if d.size ~= nil then
      local size = type(d.size) == "table" and d.size or {}
      for _, side in ipairs({ "width", "height" }) do
        if type(size[side]) ~= "number" or size[side] <= 0 then
          error("winter.nvim: dashboard.size must be { width = number, height = number }, both positive", 2)
        end
      end
    end
  end
end

return M
