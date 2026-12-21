local expect = MiniTest.expect
local T = MiniTest.new_set()

local session = require("winter.core.session")
local workspace = require("winter.core.workspace")

---A temporary workspace with a config at each of `dirs`; removed after `fn`.
local function in_tmp(dirs, fn)
  local tmp = vim.fn.resolve(vim.fn.tempname())
  for _, dir in ipairs(dirs) do
    local at = dir == "." and tmp or (tmp .. "/" .. dir)
    vim.fn.mkdir(at .. "/.winter", "p")
    vim.fn.writefile({}, at .. "/.winter/config.toml")
  end
  local ok, err = pcall(fn, tmp)
  vim.fn.delete(tmp, "rf")
  if not ok then
    error(err, 0)
  end
end

T["the root is the nearest directory above with a winter config"] = function()
  in_tmp({ "." }, function(tmp)
    vim.fn.mkdir(tmp .. "/alpha/repo/src", "p")
    vim.fn.writefile({}, tmp .. "/alpha/repo/file.lua")
    -- Services leave a .winter without a config in an environment.
    vim.fn.mkdir(tmp .. "/gamma/.winter/logs", "p")
    vim.fn.mkdir(tmp .. "/gamma/api", "p")
    expect.equality(workspace.find_root(tmp .. "/alpha/repo/src"), tmp)
    expect.equality(workspace.find_root(tmp .. "/alpha/repo/file.lua"), tmp)
    expect.equality(workspace.find_root(tmp .. "/gamma/api"), tmp)
  end)
  local outside = vim.fn.tempname()
  vim.fn.mkdir(outside, "p")
  expect.equality(workspace.find_root(outside), nil)
  vim.fn.delete(outside, "rf")
end

T["a pinned workspace overrides the buffer's only while that buffer is current"] = function()
  in_tmp({ "old", "new" }, function(tmp)
    local cwd = vim.fn.getcwd()
    local buf, other = vim.api.nvim_create_buf(true, false), vim.api.nvim_create_buf(true, false)
    vim.api.nvim_buf_set_name(buf, tmp .. "/old/file")
    vim.api.nvim_buf_set_name(other, tmp .. "/old/other")
    vim.api.nvim_set_current_buf(buf)
    vim.cmd.cd(tmp .. "/new")
    local before = workspace.find_root_from_context()
    workspace.pin(tmp .. "/new")
    local after = workspace.find_root_from_context()
    vim.api.nvim_set_current_buf(other)
    local elsewhere = workspace.find_root_from_context()
    vim.cmd.cd(cwd)
    vim.api.nvim_buf_delete(buf, { force = true })
    vim.api.nvim_buf_delete(other, { force = true })
    expect.equality({ before, after, elsewhere }, { tmp .. "/old", tmp .. "/new", tmp .. "/old" })
  end)
end

T["each checkout has its own session file"] = function()
  local dir = "/tmp/sessions"
  local file = session.session_file("/ws/alpha/winter", dir)
  expect.equality(vim.startswith(file, dir .. "/") and vim.endswith(file, ".vim"), true)
  expect.equality(session.session_file("/ws/alpha/winter", dir), file)
  -- Paths that read the same once slugged stay apart.
  local files = {}
  for _, path in ipairs({ "/ws/beta/winter", "/ws/a/b", "/ws/a-b", "/ws/a.b" }) do
    files[session.session_file(path, dir)] = true
  end
  files[file] = true
  expect.equality(vim.tbl_count(files), 5)
end

T["switching announces the new directory, with and without a session"] = function()
  local home, notify = vim.fn.getcwd(), vim.notify
  local dir = vim.fn.resolve(vim.fn.tempname())
  vim.fn.mkdir(dir .. "/target", "p")
  local got = {}
  vim.notify = function(message, level, opts)
    got[#got + 1] = { message, level, opts and opts.title }
  end
  local ok, err = pcall(function()
    session.switch_to(dir .. "/target", "beta/api", {})
    vim.cmd.cd({ home })
    local opts = { use_sessions = true, session_dir = dir .. "/sessions" }
    session.switch_to(dir .. "/target", "beta/api", opts)
    session.switch_to(dir .. "/missing", "beta/gone", opts)
  end)
  vim.notify = notify
  vim.cmd.cd({ home })
  vim.fn.delete(dir, "rf")
  expect.equality({ ok, err }, { true })
  local said =
    { "Changed directory to " .. vim.fn.fnamemodify(dir .. "/target", ":~"), vim.log.levels.INFO, "beta/api" }
  expect.equality({ got[1], got[2], #got }, { said, said, 3 })
  expect.equality(got[3][2], vim.log.levels.WARN)
end

return T
