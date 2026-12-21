---@mod winter.pickers.workspaces The workspaces picker
---@brief [[
--- Every winter workspace below the configured directories. The preview is a small
--- dashboard of the highlighted one: a heatmap with a row per environment and a
--- square per repo, the checkouts that need attention, and recent commits.
---@brief ]]

local canvas = require("winter.ui.canvas")
local cells = require("winter.status.cells")
local document = require("winter.status.document")
local process = require("winter.core.process")

local M = {}

---@class winter.WorkspacesDeps
---@field config Winter.Config
---@field cli winter.Cli
---@field git winter.Git
---@field runner winter.Runner to run `find`
---@field switch_to fun(path: string, label: string, workspace_root: string)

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
---@field log winter.Commit[]|nil
---@field status table|nil decoded status document
---@field err string|nil why there is no status

---Lay out the mini dashboard.
---@param info winter.WorkspaceInfo
---@return winter.Canvas
function M.build_preview(info)
  local out = canvas.canvas()

  out:add({ "❄ ", "Special" }, { info.name, "Title" }, { info.owner and ("  " .. info.owner) or "", "Comment" })
  local place = { { vim.fn.fnamemodify(info.root, ":~"), "Directory" } }
  if info.git then
    local checkout = document.checkout(info.name, info.git)
    place[#place + 1] = { "  " .. (checkout.branch or "?") .. "  ", "Identifier" }
    vim.list_extend(place, canvas.cell_segments(cells.checkout(checkout)))
  end
  out:add(unpack(place))
  out:add({ "" })

  local status = info.status
  if info.err then
    out:add({ "winter cannot read this workspace", "DiagnosticError" })
    for _, line in ipairs(vim.split(vim.trim(info.err), "\n")) do
      out:add({ line, "Comment" })
    end
  elseif not status then
    out:add({ "Reading status…", "Comment" })
  else
    local by_label = cells.of_status(status)
    local envs = status.environments or {}
    local standalones = status.standalones or {}
    out:add({
      table.concat({
        plural(#envs, "environment"),
        plural(#(status.projects or {}), "project"),
        plural(#standalones, "standalone"),
      }, "  ·  "),
    })

    -- One column per repo, in the order the environments list them.
    local repos, name_width = document.repos(status).repos, 0
    for _, env in ipairs(envs) do
      name_width = math.max(name_width, vim.api.nvim_strwidth(env.name))
    end

    local attention = {}
    if #envs > 0 then
      out:add({ "" })
    end
    for _, env in ipairs(envs) do
      local row = { { env.name .. (" "):rep(name_width - vim.api.nvim_strwidth(env.name) + 2), "SnacksPickerFile" } }
      for _, repo in ipairs(repos) do
        local label = env.name .. "/" .. repo
        local cell = by_label[label]
        local group = cell and cells.most_pressing(cell)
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
      out:add(unpack(row))
    end
    if #attention > 0 then
      out:add({ "" })
      out:add(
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
      if cells.most_pressing(by_label[checkout.repo]) then
        attention[#attention + 1] = checkout.repo
      end
    end
    out:add({ "" })
    if #attention == 0 then
      out:add({ "All clean ", "WinterDashAhead" }, { "❄", "Special" })
    else
      out:add({ ("Needs attention (%d)"):format(#attention), "Title" })
      local width = 0
      for i = 1, math.min(#attention, MAX_ATTENTION) do
        width = math.max(width, vim.api.nvim_strwidth(attention[i]))
      end
      for i = 1, math.min(#attention, MAX_ATTENTION) do
        local label = attention[i]
        out:add(
          { label .. (" "):rep(width - vim.api.nvim_strwidth(label) + 2) },
          unpack(canvas.cell_segments(by_label[label]))
        )
      end
      if #attention > MAX_ATTENTION then
        out:add({ ("… and %d more"):format(#attention - MAX_ATTENTION), "Comment" })
      end
    end
  end

  out:add_commits(info.log)
  return out
end

---Open the workspaces picker.
---@param deps winter.WorkspacesDeps
function M.open(deps)
  local ok_snacks, Snacks = pcall(require, "snacks")
  if not ok_snacks or type(Snacks) ~= "table" or not Snacks.picker then
    vim.notify("winter.nvim: snacks.nvim is required (folke/snacks.nvim)", vim.log.levels.ERROR)
    return
  end
  local cfg = deps.config
  require("winter.ui.highlights").setup(cfg.dashboard)
  -- A preview must not download: a workspace may select a release that is not installed.
  local offline = require("winter.core.cli").runs_python(deps.cli.args) and deps.cli
    or deps.cli:with_args({ "--offline" })

  local cwd = vim.fn.getcwd()
  local name_width = 0
  ---@type table<string, winter.WorkspaceInfo>
  local infos = {}

  local function finder(_finder_opts, ctx)
    return function(cb)
      local roots, urls
      local function resume()
        ctx.async:resume()
      end
      -- `find` also fails on one unreadable directory, so use whatever it printed.
      process.collect(deps.runner, M.build_find_argv(cfg.workspaces), {}, function(files)
        roots, urls = M.parse_roots(files), {}
        local pending = #roots
        if pending == 0 then
          resume()
        end
        for _, root in ipairs(roots) do
          deps.git:remote_url(root, function(url)
            urls[root] = url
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
        info[field] = value
        on_change()
      end
    end
    deps.git:porcelain(root, store("git"))
    deps.git:log(root, 10, store("log"))
    offline:status(root, function(status, err)
      info.status, info.err = status, err
      on_change()
    end)
  end

  local function show(ctx)
    local item, view = ctx.item, ctx.preview
    local root = item.winter_path
    view:reset()
    view:minimal()
    view:set_title(infos[root].name)
    canvas.draw_preview(view, M.build_preview(infos[root]))
    load(root, function()
      if not ctx.picker.closed and view.item and view.item.winter_path == root and view.win:buf_valid() then
        canvas.draw_preview(view, M.build_preview(infos[root]))
      end
    end)
  end

  local picker_opts = {
    title = "Winter Workspaces",
    finder = finder,
    format = format_item,
    preview = show,
    show_delay = 0,
    layout = cfg.picker.layout,
    confirm = function(picker, item)
      picker:close()
      if item then
        vim.schedule(function()
          deps.switch_to(item.winter_path, infos[item.winter_path].name, item.winter_path)
        end)
      end
    end,
  }
  Snacks.picker.pick(picker_opts)
end

return M
