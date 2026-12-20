---@mod winter.tui winter's own terminal dashboard in a floating window
---@brief [[
--- Runs the CLI's full dashboard inside Neovim instead of drawing a copy of it.
--- Every key goes to the dashboard; quitting it (`q`) closes the window, and runs
--- `on_quit` when given.
---@brief ]]

local M = {}

---@type { win: integer, buf: integer, job: integer, group: integer }|nil
local current

---Keep focus in a floating window: entering a regular window of the same tab
--- puts the cursor straight back. Other floats and other tabs are unaffected.
---@param win integer
---@param group integer autocmd group that lives as long as the window
function M.trap_focus(win, group)
  local tab = vim.api.nvim_win_get_tabpage(win)
  vim.api.nvim_create_autocmd("WinEnter", {
    group = group,
    callback = function()
      vim.schedule(function()
        if
          vim.api.nvim_win_is_valid(win)
          and vim.api.nvim_get_current_tabpage() == tab
          and vim.api.nvim_win_get_config(0).relative == ""
        then
          vim.api.nvim_set_current_win(win)
        end
      end)
    end,
  })
end

---Build the argv that starts the CLI's dashboard.
---@param cfg Winter.Config
---@param global_args string[]
---@return string[]
function M.build_argv(cfg, global_args)
  local cli = require("winter.cli")
  local subcommand = cli.runs_python(global_args) and { "dashboard" } or { "workspace", "dashboard" }
  return cli.build_argv(cfg.winter_cmd, global_args, subcommand)
end

---Close the dashboard and stop its process; no-op when it is not open.
function M.close()
  local state = current
  if not state then
    return
  end
  current = nil
  pcall(vim.api.nvim_del_augroup_by_id, state.group)
  pcall(vim.fn.jobstop, state.job)
  if vim.api.nvim_win_is_valid(state.win) then
    pcall(vim.api.nvim_win_close, state.win, true)
  end
  if vim.api.nvim_buf_is_valid(state.buf) then
    pcall(vim.api.nvim_buf_delete, state.buf, { force = true })
  end
end

---Toggle the dashboard.
---@param cfg Winter.Config
---@param opts? { winter_args?: string[], on_quit?: fun() } `on_quit` runs after the
--- dashboard is quit cleanly, not when it fails or its window is closed some other way
function M.open(cfg, opts)
  if current then
    local here = vim.api.nvim_win_is_valid(current.win)
      and vim.api.nvim_win_get_tabpage(current.win) == vim.api.nvim_get_current_tabpage()
    M.close()
    if here then
      return
    end
  end

  local root = require("winter.workspace").find_root_from_context()
  if not root then
    vim.notify("winter.nvim: not inside a winter workspace", vim.log.levels.WARN)
    return
  end
  local ok_snacks, Snacks = pcall(require, "snacks")
  if not ok_snacks or type(Snacks) ~= "table" or not Snacks.win then
    vim.notify("winter.nvim: snacks.nvim is required (folke/snacks.nvim)", vim.log.levels.ERROR)
    return
  end
  if vim.fn.executable(cfg.winter_cmd) == 0 then
    vim.notify(("winter.nvim: winter CLI not found (looked for %q)"):format(cfg.winter_cmd), vim.log.levels.ERROR)
    return
  end

  local size = type(cfg.dashboard.size) == "table" and cfg.dashboard.size or { width = 0.9, height = 0.9 }
  local buf = vim.api.nvim_create_buf(false, true)
  local win = Snacks.win.new({
    buf = buf,
    position = "float",
    width = size.width,
    height = size.height,
    border = cfg.dashboard.border,
    title = cfg.dashboard.title,
    title_pos = cfg.dashboard.title and "center" or nil,
    enter = true,
    minimal = true,
    keys = { q = false },
  }).win

  local job_opts = {
    cwd = root,
    env = { COLORTERM = "truecolor" },
    on_exit = function(_, code)
      vim.schedule(function()
        if not current or current.buf ~= buf then
          return
        end
        if code ~= 0 then
          -- Leave the output on screen: it says what went wrong.
          vim.notify(("winter.nvim: the dashboard exited with code %d"):format(code), vim.log.levels.ERROR)
          return
        end
        M.close()
        if opts and opts.on_quit then
          opts.on_quit()
        end
      end)
    end,
  }
  local argv = M.build_argv(cfg, (opts and opts.winter_args) or cfg.winter_args)
  local job
  if vim.fn.has("nvim-0.11") == 1 then
    job_opts.term = true
    job = vim.fn.jobstart(argv, job_opts)
  else
    job = vim.fn.termopen(argv, job_opts)
  end

  local group = vim.api.nvim_create_augroup("winter_tui", { clear = true })
  current = { win = win, buf = buf, job = job, group = group }
  M.trap_focus(win, group)
  -- Dashboard actions may drive this Neovim through its command line, and diffs
  -- open in another tab. Either way, give the keyboard back to the dashboard.
  vim.api.nvim_create_autocmd({ "BufEnter", "WinEnter", "CmdlineLeave" }, {
    group = group,
    callback = function()
      vim.schedule(function()
        if current and current.buf == buf and vim.api.nvim_get_current_buf() == buf and vim.fn.mode() ~= "c" then
          vim.cmd.startinsert()
        end
      end)
    end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    pattern = tostring(win),
    callback = vim.schedule_wrap(function()
      if current and current.buf == buf then
        M.close()
      end
    end),
  })
  vim.cmd.startinsert()
end

return M
