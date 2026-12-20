---@mod winter.workspaces Workspaces picker feature module
---@brief [[
--- Finds every winter workspace below the configured directories and offers
--- them in a picker. The preview is a small dashboard of the highlighted one:
--- a heatmap with a row per environment and a square per repo, the checkouts
--- that need attention, and recent commits.
---
--- Entry point: `M.open(cfg)`.
---@brief ]]

local M = {}

local MARKER = "/.winter/config.toml"
local MAX_ATTENTION = 15

---Build the `find` command that locates workspace config files.
--- Hidden directories and bulky build output are skipped.
---@param search Winter.WorkspacesConfig
---@return string[] argv
function M.build_find_argv(search)
  local argv = { "find", "-H" }
  for _, dir in ipairs(search.dirs) do
    argv[#argv + 1] = vim.fs.normalize(dir)
  end
  -- stylua: ignore
  return vim.list_extend(argv, {
    "-mindepth", "1", "-maxdepth", tostring(search.depth + 2),
    "(", "-name", "node_modules", "-o", "-name", "target", "-o", "(", "-name", ".*", "!", "-name", ".winter", ")", ")",
    "-prune", "-o", "-path", "*" .. MARKER, "-print",
  })
end

---Turn found config files into workspace roots, sorted by path.
--- A workspace inside another is dropped: those are worktrees, nested trials and
--- fixtures of the outer one.
---@param files string[]
---@return string[] roots
function M.parse_roots(files)
  local found, roots = {}, {}
  for _, file in ipairs(files) do
    if vim.endswith(file, MARKER) then
      found[file:sub(1, -#MARKER - 1)] = true
    end
  end
  for root in pairs(found) do
    local nested = false
    for parent in vim.fs.parents(root) do
      nested = nested or found[parent] == true
    end
    if not nested then
      roots[#roots + 1] = root
    end
  end
  table.sort(roots)
  return roots
end

---The repo name and its owner from a remote URL; the directory name without one.
---@param url string|nil
---@param root string
---@return string name
---@return string|nil owner
function M.repo_name(url, root)
  local owner, name = (url or ""):gsub("/+$", ""):gsub("%.git$", ""):match("([^/:]+)/([^/:]+)$")
  return name or vim.fs.basename(root), owner
end

-- Heatmap color of a worktree: the most pressing thing in its status cell.
local PRIORITY =
  { "WinterDashDirty", "WinterDashDiverged", "WinterDashBehind", "WinterDashUnborn", "WinterDashAhead" }

---@param cell winter.StatusCell
---@return string|nil hl_group nil when clean
local function pressing(cell)
  for _, group in ipairs(PRIORITY) do
    for _, span in ipairs(cell.spans) do
      if span[3] == group then
        return group
      end
    end
  end
end

---@param count integer
---@param noun string
local function plural(count, noun)
  return ("%d %s%s"):format(count, noun, count == 1 and "" or "s")
end

---@class winter.WorkspaceInfo What is known of a workspace so far; fields fill in as reads finish.
---@field name string
---@field owner string|nil
---@field root string
---@field git string[]|nil `git status --porcelain=v2 --branch` lines
---@field log string[]|nil commit lines
---@field status table|nil decoded status document
---@field err string|nil why there is no status

---Lay out the mini dashboard.
---@param info winter.WorkspaceInfo
---@return winter.Canvas
function M.build_preview(info)
  local preview = require("winter.preview")
  local worktrees = require("winter.worktrees")
  local canvas = preview.canvas()

  canvas:add({ "❄ ", "Special" }, { info.name, "Title" }, { info.owner and ("  " .. info.owner) or "", "Comment" })
  local place = { { vim.fn.fnamemodify(info.root, ":~"), "Directory" } }
  if info.git then
    local branch
    for _, line in ipairs(info.git) do
      branch = branch or line:match("^# branch%.head (.*)$")
    end
    place[#place + 1] = { "  " .. (branch or "?") .. "  ", "Identifier" }
    vim.list_extend(place, preview.cell_segments(worktrees.build_workspace_cell(info.git)))
  end
  canvas:add(unpack(place))
  canvas:add({ "" })

  local status = info.status
  if info.err then
    canvas:add({ "winter cannot read this workspace", "DiagnosticError" })
    for _, line in ipairs(vim.split(vim.trim(info.err), "\n")) do
      canvas:add({ line, "Comment" })
    end
  elseif not status then
    canvas:add({ "Reading status…", "Comment" })
  else
    local cells = worktrees.build_status_cells(status)
    local envs = status.environments or {}
    local standalones = status.standalones or {}
    canvas:add({
      table.concat({
        plural(#envs, "environment"),
        plural(#(status.projects or {}), "project"),
        plural(#standalones, "standalone"),
      }, "  ·  "),
    })

    -- One column per repo, in the order environments list them.
    local repos, seen, name_width = {}, {}, 0
    for _, env in ipairs(envs) do
      name_width = math.max(name_width, vim.api.nvim_strwidth(env.name))
      for _, wt in ipairs(env.worktrees or {}) do
        if not seen[wt.repo] then
          seen[wt.repo] = true
          repos[#repos + 1] = wt.repo
        end
      end
    end

    local attention = {}
    if #envs > 0 then
      canvas:add({ "" })
    end
    for _, env in ipairs(envs) do
      local row = { { env.name .. (" "):rep(name_width - vim.api.nvim_strwidth(env.name) + 2), "SnacksPickerFile" } }
      for _, repo in ipairs(repos) do
        local label = env.name .. "/" .. repo
        local cell = cells[label]
        local group = cell and pressing(cell)
        if group then
          attention[#attention + 1] = label
        end
        row[#row + 1] = { (not cell and " " or group and "■" or "□") .. " ", group or "WinterDashClean" }
      end
      if env.port_base then
        row[#row + 1] = { (" :%d"):format(env.port_base), "Comment" }
      end
      if env.feature_branch then
        row[#row + 1] = { "  " .. env.feature_branch, "Identifier" }
      end
      canvas:add(unpack(row))
    end
    if #attention > 0 then
      canvas:add({ "" })
      canvas:add(
        { "□ ", "WinterDashClean" },
        { "clean  " },
        { "■ ", "WinterDashAhead" },
        { "ahead  " },
        { "■ ", "WinterDashBehind" },
        { "behind  " },
        { "■ ", "WinterDashDirty" },
        { "uncommitted  " },
        { "■ ", "WinterDashDiverged" },
        { "off its remote" }
      )
    end

    for _, checkout in ipairs(standalones) do
      if pressing(cells[checkout.repo]) then
        attention[#attention + 1] = checkout.repo
      end
    end
    canvas:add({ "" })
    if #attention == 0 then
      canvas:add({ "All clean ", "WinterDashAhead" }, { "❄", "Special" })
    else
      canvas:add({ ("Needs attention (%d)"):format(#attention), "Title" })
      local width = 0
      for i = 1, math.min(#attention, MAX_ATTENTION) do
        width = math.max(width, vim.api.nvim_strwidth(attention[i]))
      end
      for i = 1, math.min(#attention, MAX_ATTENTION) do
        local label = attention[i]
        canvas:add(
          { label .. (" "):rep(width - vim.api.nvim_strwidth(label) + 2) },
          unpack(preview.cell_segments(cells[label]))
        )
      end
      if #attention > MAX_ATTENTION then
        canvas:add({ ("… and %d more"):format(#attention - MAX_ATTENTION), "Comment" })
      end
    end
  end

  canvas:add_commits(info.log)
  return canvas
end

---Open the workspaces picker.
---@param cfg Winter.Config plugin configuration
function M.open(cfg)
  local ok_snacks, Snacks = pcall(require, "snacks")
  if not ok_snacks or type(Snacks) ~= "table" or not Snacks.picker then
    vim.notify("winter.nvim: snacks.nvim is required (folke/snacks.nvim)", vim.log.levels.ERROR)
    return
  end

  local cli = require("winter.cli")
  local dashboard = require("winter.dashboard")
  local preview = require("winter.preview")
  dashboard.setup_highlights()

  local cwd = vim.fn.getcwd()
  local name_width = 0
  ---@type table<string, winter.WorkspaceInfo>
  local infos = {}

  local function finder(_finder_opts, ctx)
    return function(cb)
      local roots, urls
      local function resume()
        vim.schedule(function()
          ctx.async:resume()
        end)
      end
      -- `find` also fails on one unreadable directory, so use whatever it printed.
      cli.run_lines_async(M.build_find_argv(cfg.workspaces), function(files)
        roots, urls = M.parse_roots(files), {}
        local pending = #roots
        if pending == 0 then
          resume()
        end
        for _, root in ipairs(roots) do
          cli.run_git_async(root, { "config", "--get", "remote.origin.url" }, function(lines)
            urls[root] = lines and lines[1]
            pending = pending - 1
            if pending == 0 then
              resume()
            end
          end)
        end
      end)
      ctx.async:suspend()

      if #roots == 0 then
        vim.schedule(function()
          vim.notify(
            "winter.nvim: no winter workspaces under " .. table.concat(cfg.workspaces.dirs, ", "),
            vim.log.levels.WARN
          )
        end)
        return
      end
      local items = ctx.async:schedule(function()
        local built = {}
        for _, root in ipairs(roots) do
          local name, owner = M.repo_name(urls[root], root)
          name_width = math.max(name_width, vim.api.nvim_strwidth(name))
          infos[root] = { name = name, owner = owner, root = root }
          built[#built + 1] = { text = table.concat({ name, owner or "", root }, " "), winter_path = root }
        end
        return built
      end)
      for _, item in ipairs(items) do
        cb(item)
      end
    end
  end

  local function format_item(item)
    local root, name = item.winter_path, infos[item.winter_path].name
    local here = cwd == root or vim.startswith(cwd, root .. "/")
    return {
      { here and "● " or "  ", "Special" },
      { name .. (" "):rep(name_width - vim.api.nvim_strwidth(name) + 2), "SnacksPickerFile" },
      { vim.fn.fnamemodify(root, ":~"), "Comment" },
    }
  end

  ---Read a workspace once per picker; `on_change` runs on the main loop after each read.
  local loading = {}
  local function load(root, on_change)
    if loading[root] then
      return
    end
    loading[root] = true
    local info = infos[root]
    ---@param field string
    local function store(field)
      return function(value)
        vim.schedule(function()
          info[field] = value
          on_change()
        end)
      end
    end
    cli.run_git_async(root, { "status", "--porcelain=v2", "--branch" }, store("git"))
    cli.run_git_async(root, { "log", "-n", "10", preview.LOG_FORMAT }, store("log"))
    -- A preview must not download: a workspace may select a release that is not installed.
    local args = vim.deepcopy(cfg.winter_args)
    if not cli.runs_python(args) then
      args[#args + 1] = "--offline"
    end
    cli.run_status_async(root, cfg, args, function(result, err)
      vim.schedule(function()
        if result then
          info.status, info.err = dashboard.parse_status(result.stdout)
        else
          info.err = err
        end
        on_change()
      end)
    end)
  end

  local function show(ctx)
    local item, view = ctx.item, ctx.preview
    local root = item.winter_path
    view:reset()
    view:minimal()
    view:set_title(infos[root].name)
    preview.draw(view, M.build_preview(infos[root]))
    load(root, function()
      if not ctx.picker.closed and view.item and view.item.winter_path == root and view.win:buf_valid() then
        preview.draw(view, M.build_preview(infos[root]))
      end
    end)
  end

  local picker_opts = {
    title = "Winter Workspaces",
    finder = finder,
    format = format_item,
    preview = show,
    show_delay = 0,
    confirm = function(picker, item)
      picker:close()
      if item then
        vim.schedule(function()
          require("winter").switch_to(item.winter_path, infos[item.winter_path].name)
          require("winter.workspace").pin(item.winter_path)
        end)
      end
    end,
  }
  if cfg.picker and cfg.picker.layout then
    picker_opts.layout = cfg.picker.layout
  end
  Snacks.picker.pick(picker_opts)
end

return M
