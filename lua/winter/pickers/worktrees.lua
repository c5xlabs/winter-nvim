---@mod winter.pickers.worktrees The worktrees picker
---@brief [[
--- Every worktree of the environments, every standalone, and the workspace repo
--- itself, to change directory into. The list comes from a fast CLI call and shows
--- at once; the git status of each fills in when the status document has been read,
--- written as in the dashboard (see winter.status.cells). `<c-s>` hides or shows it.
--- The preview shows the branch, the changed files and the recent commits.
---@brief ]]

local canvas = require("winter.ui.canvas")
local cells = require("winter.status.cells")
local document = require("winter.status.document")

local M = {}

local TITLE = "Winter Worktrees"
-- The label the CLI gives the workspace repo itself.
local WORKSPACE_LABEL = "<workspace>"

---@class winter.WorktreesDeps
---@field config Winter.Config
---@field cli winter.Cli
---@field git winter.Git
---@field find_root fun(): string|nil
---@field switch_to fun(path: string, label: string)

local CHANGE_HL = { ["?"] = "Comment", A = "Added", D = "Removed", U = "DiagnosticError" }

---The group of a two-letter git status code.
---@param code string
---@return string
local function change_hl(code)
  local kind = code:find("U") and "U" or vim.trim(code):sub(1, 1)
  return CHANGE_HL[kind] or "Changed"
end

---Lay out the preview of one checkout.
---@param path string
---@param status_lines string[]|nil `git status --short --branch`, nil when git failed
---@param commits winter.Commit[]|nil
---@return winter.Canvas
function M.build_preview(path, status_lines, commits)
  local out = canvas.canvas()
  out:add({ vim.fn.fnamemodify(path, ":~"), "Directory" })
  if not status_lines then
    out:add({ "" })
    out:add({ "git status failed here", "DiagnosticError" })
    return out
  end
  local changes = {}
  for _, line in ipairs(status_lines) do
    if vim.startswith(line, "## ") then
      out:add({ line:sub(4), "Title" })
    else
      changes[#changes + 1] = line
    end
  end
  out:add({ "" })
  if #changes == 0 then
    out:add({ "No uncommitted changes", "Comment" })
  else
    out:add({ ("Uncommitted changes (%d)"):format(#changes), "Title" })
    for _, line in ipairs(changes) do
      local code = line:sub(1, 2)
      out:add({ code, change_hl(code) }, { line:sub(3) })
    end
  end
  out:add_commits(commits)
  return out
end

---Read a checkout and lay out its preview.
---@param git winter.Git
---@param path string
---@param on_done fun(preview: winter.Canvas)
local function load_preview(git, path, on_done)
  local status_lines, commits
  local pending = 2
  local function finish()
    pending = pending - 1
    if pending == 0 then
      on_done(M.build_preview(path, status_lines, commits))
    end
  end
  git:short_status(path, function(lines)
    status_lines = lines
    finish()
  end)
  git:log(path, 30, function(log)
    commits = log
    finish()
  end)
end

---Open the picker.
---@param deps winter.WorktreesDeps
function M.open(deps)
  local root = deps.find_root()
  if not root then
    return vim.notify("winter.nvim: not inside a winter workspace", vim.log.levels.WARN)
  end
  if vim.fn.executable(deps.config.winter_cmd) == 0 then
    return vim.notify(
      ("winter.nvim: winter CLI not found on PATH (looked for %q)"):format(deps.config.winter_cmd),
      vim.log.levels.ERROR
    )
  end
  local ok, Snacks = pcall(require, "snacks")
  if not ok or type(Snacks) ~= "table" or not Snacks.picker then
    return vim.notify("winter.nvim: snacks.nvim is required (folke/snacks.nvim)", vim.log.levels.ERROR)
  end
  require("winter.ui.highlights").setup(deps.config.dashboard)

  local show_status = true
  local status_cells = {} ---@type table<string, winter.StatusCell>
  local label_width = 0

  local function format(item)
    local label = item.winter_label
    local cell = show_status and status_cells[label]
    if not cell then
      return { { label, "SnacksPickerFile" } }
    end
    return vim.list_extend(
      { { canvas.pad(label, label_width), "SnacksPickerFile" }, { "  " } },
      canvas.cell_segments(cell)
    )
  end

  -- The list is read off the main loop; snacks shows the picker meanwhile, and drops
  -- the finder at the suspend point if the picker closes first.
  local function finder(_, ctx)
    return function(cb)
      local items, err
      deps.cli:worktrees(root, function(found, fail)
        items, err = found, fail
        ctx.async:resume()
      end)
      ctx.async:suspend()
      if err or not items or #items == 0 then
        vim.schedule(function()
          if err then
            vim.notify("winter.nvim: " .. err, vim.log.levels.ERROR)
          else
            vim.notify("winter.nvim: no winter repos found", vim.log.levels.WARN)
          end
        end)
        return
      end
      -- Widths are measured on the main loop; snacks runs this from a fast context.
      label_width = ctx.async:schedule(function()
        local width = 0
        for _, item in ipairs(items) do
          width = math.max(width, vim.api.nvim_strwidth(item.label))
        end
        return width
      end)
      for _, item in ipairs(items) do
        cb({ text = item.label, winter_label = item.label, winter_path = item.path })
      end
    end
  end

  local function preview(ctx)
    local item, view = ctx.item, ctx.preview
    view:reset()
    view:minimal()
    view:set_title(item.winter_label)
    load_preview(deps.git, item.winter_path, function(out)
      -- The cursor may have moved on, or the picker closed, while git ran.
      if not ctx.picker.closed and view.item == item and view.win:buf_valid() then
        canvas.draw_preview(view, out)
      end
    end)
  end

  local picker = Snacks.picker.pick({
    title = TITLE .. " — loading status…",
    finder = finder,
    format = format,
    preview = preview,
    layout = deps.config.picker.layout,
    -- Open at once, in a loading state: snacks otherwise waits up to 5s for items.
    show_delay = 0,
    confirm = function(self, item)
      self:close()
      if item then
        vim.schedule(function()
          deps.switch_to(item.winter_path, item.winter_label)
        end)
      end
    end,
    actions = {
      winter_toggle_status = function(self)
        show_status = not show_status
        self.list:update({ force = true })
      end,
    },
    win = {
      input = { keys = { ["<c-s>"] = { "winter_toggle_status", mode = { "i", "n" }, desc = "Toggle git status" } } },
    },
  })
  if not picker then
    return
  end

  -- The status of the worktrees and standalones, and of the workspace repo.
  local pending = 2
  local function deliver(found, err)
    pending = pending - 1
    if picker.closed then
      return
    end
    if err then
      vim.notify("winter.nvim: git status unavailable: " .. err, vim.log.levels.WARN)
    end
    status_cells = vim.tbl_extend("force", status_cells, found or {})
    if pending == 0 then
      picker.title = TITLE
      picker:update_titles()
    end
    picker.list:update({ force = true })
  end
  deps.cli:status(root, function(status, err)
    deliver(status and cells.of_status(status), err)
  end)
  deps.git:porcelain(root, function(lines)
    deliver(lines and { [WORKSPACE_LABEL] = cells.checkout(document.checkout(WORKSPACE_LABEL, lines)) })
  end)
end

return M
