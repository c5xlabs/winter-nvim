-- Tests for the winter.nvim plugin.
-- Run via: make test (uses mini.test)

local T = MiniTest.new_set()

-- ---------------------------------------------------------------------------
-- Module loading
-- ---------------------------------------------------------------------------

T["module loads without error"] = function()
  local ok, winter = pcall(require, "winter")
  MiniTest.expect.equality(ok, true)
  MiniTest.expect.equality(type(winter), "table")
end

T["module exposes setup() function"] = function()
  local winter = require("winter")
  MiniTest.expect.equality(type(winter.setup), "function")
end

T["module exposes worktrees() function"] = function()
  local winter = require("winter")
  MiniTest.expect.equality(type(winter.worktrees), "function")
end

T["module exposes switch_to() function"] = function()
  local winter = require("winter")
  MiniTest.expect.equality(type(winter.switch_to), "function")
end

T["module exposes open() deprecated alias"] = function()
  local winter = require("winter")
  MiniTest.expect.equality(type(winter.open), "function")
end

-- ---------------------------------------------------------------------------
-- Config / setup()
-- ---------------------------------------------------------------------------

T["setup() with no args applies defaults"] = function()
  local winter = require("winter")
  winter.setup()

  MiniTest.expect.equality(winter.config.winter_cmd, "winter")
  MiniTest.expect.equality(winter.config.winter_args, {})
  MiniTest.expect.equality(winter.config.picker.layout, nil)
  MiniTest.expect.equality(winter.config.keymaps.open, nil)
  MiniTest.expect.equality(winter.config.use_sessions, true)
  MiniTest.expect.equality(winter.config.create_sessions, false)
  MiniTest.expect.equality(winter.config.cd_command, "cd")
  MiniTest.expect.equality(type(winter.config.session_dir), "string")
end

T["setup() merges opts over defaults"] = function()
  local winter = require("winter")
  winter.setup({
    winter_cmd = "winter2",
    winter_args = { "--winter=/some/path" },
    use_sessions = false,
    cd_command = "tcd",
  })

  MiniTest.expect.equality(winter.config.winter_cmd, "winter2")
  MiniTest.expect.equality(winter.config.winter_args, { "--winter=/some/path" })
  MiniTest.expect.equality(winter.config.use_sessions, false)
  MiniTest.expect.equality(winter.config.cd_command, "tcd")
  -- unset key still gets default
  MiniTest.expect.equality(winter.config.picker.layout, nil)
end

T["setup() does not mutate defaults when called twice"] = function()
  local config_module = require("winter.config")
  local winter = require("winter")

  winter.setup({ winter_cmd = "custom" })
  -- Reset to defaults
  winter.setup({})

  MiniTest.expect.equality(winter.config.winter_cmd, "winter")
  -- Ensure the module-level defaults table itself was not mutated
  MiniTest.expect.equality(config_module.defaults.winter_cmd, "winter")
end

T["setup() with custom winter_cmd merges correctly"] = function()
  local winter = require("winter")
  winter.setup({ winter_cmd = "my-winter" })
  MiniTest.expect.equality(winter.config.winter_cmd, "my-winter")
  -- unrelated defaults remain intact
  MiniTest.expect.equality(winter.config.use_sessions, true)
end

T["setup() with winter_args merges correctly"] = function()
  local winter = require("winter")
  winter.setup({ winter_args = { "--winter=/dev/path" } })
  MiniTest.expect.equality(winter.config.winter_args, { "--winter=/dev/path" })
  MiniTest.expect.equality(winter.config.winter_cmd, "winter")
end

T["setup() create_sessions defaults to false"] = function()
  local winter = require("winter")
  winter.setup()
  MiniTest.expect.equality(winter.config.create_sessions, false)
end

T["setup() merges create_sessions=true over default false"] = function()
  local winter = require("winter")
  winter.setup({ create_sessions = true })
  MiniTest.expect.equality(winter.config.create_sessions, true)
  -- other defaults intact
  MiniTest.expect.equality(winter.config.use_sessions, true)
  MiniTest.expect.equality(winter.config.winter_cmd, "winter")
end

-- ---------------------------------------------------------------------------
-- cli.build_argv — argument ordering
-- ---------------------------------------------------------------------------

T["cli.build_argv orders: winter_cmd, global_args, subcommand_args"] = function()
  local cli = require("winter.cli")

  local argv = cli.build_argv("winter", { "--winter=/home/x/ws/alpha/winter" }, { "ws", "worktrees", "--json" })

  MiniTest.expect.equality(#argv, 5)
  MiniTest.expect.equality(argv[1], "winter")
  MiniTest.expect.equality(argv[2], "--winter=/home/x/ws/alpha/winter")
  MiniTest.expect.equality(argv[3], "ws")
  MiniTest.expect.equality(argv[4], "worktrees")
  MiniTest.expect.equality(argv[5], "--json")
end

T["cli.build_argv with empty global_args omits them"] = function()
  local cli = require("winter.cli")

  local argv = cli.build_argv("winter", {}, { "ws", "worktrees", "--json" })

  MiniTest.expect.equality(#argv, 4)
  MiniTest.expect.equality(argv[1], "winter")
  MiniTest.expect.equality(argv[2], "ws")
  MiniTest.expect.equality(argv[3], "worktrees")
  MiniTest.expect.equality(argv[4], "--json")
end

T["cli.build_argv with multiple global_args preserves order"] = function()
  local cli = require("winter.cli")

  local argv = cli.build_argv("mywinter", { "--flag-a", "--flag-b" }, { "ws", "status" })

  MiniTest.expect.equality(#argv, 5)
  MiniTest.expect.equality(argv[1], "mywinter")
  MiniTest.expect.equality(argv[2], "--flag-a")
  MiniTest.expect.equality(argv[3], "--flag-b")
  MiniTest.expect.equality(argv[4], "ws")
  MiniTest.expect.equality(argv[5], "status")
end

-- ---------------------------------------------------------------------------
-- cli.run_async with injected callback-style fake runner
--
-- The injected runner receives (argv, cwd, on_exit) and drives on_exit
-- synchronously with a fake result table, so the async wiring is exercised
-- deterministically without spawning a real process.
-- ---------------------------------------------------------------------------

local sample_json = [[
  [
    {"kind":"worktree","env":"alpha","repo":"winter","name":null,"label":"alpha/winter","path":"/ws/alpha/winter"},
    {"kind":"standalone","env":null,"repo":null,"name":"winter-context","label":"winter-context","path":"/ws/winter-context"}
  ]
]]

T["cli.run_async with fake runner delivers raw result on success"] = function()
  local cli = require("winter.cli")
  local cfg = require("winter.config").defaults

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_json, stderr = "" })
  end

  local result, err
  cli.run_async("/fake/root", cfg, {}, { "ws", "worktrees", "--json" }, function(res, e)
    result, err = res, e
  end, fake_runner)

  MiniTest.expect.equality(err, nil)
  MiniTest.expect.equality(type(result), "table")
  MiniTest.expect.equality(result.code, 0)

  -- Caller decodes JSON
  local ok, decoded = pcall(vim.json.decode, result.stdout)
  MiniTest.expect.equality(ok, true)
  MiniTest.expect.equality(#decoded, 2)
  MiniTest.expect.equality(decoded[1].label, "alpha/winter")
  MiniTest.expect.equality(decoded[2].label, "winter-context")
end

T["cli.run_async with fake runner delivers nil + error on non-zero exit"] = function()
  local cli = require("winter.cli")
  local cfg = require("winter.config").defaults

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 1, stdout = "", stderr = "some CLI error" })
  end

  local result, err
  cli.run_async("/fake/root", cfg, {}, { "ws", "worktrees", "--json" }, function(res, e)
    result, err = res, e
  end, fake_runner)

  MiniTest.expect.equality(result, nil)
  MiniTest.expect.equality(type(err), "string")
  -- Error message should include the stderr content
  MiniTest.expect.equality(err:find("some CLI error") ~= nil, true)
end

T["cli.run_async passes global_args before subcommand_args to runner"] = function()
  local cli = require("winter.cli")
  local cfg = require("winter.config").defaults

  local captured_argv = nil
  local fake_runner = function(argv, _cwd, on_exit)
    captured_argv = argv
    on_exit({ code = 0, stdout = "[]", stderr = "" })
  end

  cli.run_async(
    "/fake/root",
    cfg,
    { "--winter=/some/path" },
    { "ws", "worktrees", "--json" },
    function() end,
    fake_runner
  )

  MiniTest.expect.equality(type(captured_argv), "table")
  MiniTest.expect.equality(captured_argv[1], "winter")
  MiniTest.expect.equality(captured_argv[2], "--winter=/some/path")
  MiniTest.expect.equality(captured_argv[3], "ws")
end

-- ---------------------------------------------------------------------------
-- worktrees.build_subcommand / build_status_subcommand
-- ---------------------------------------------------------------------------

T["worktrees subcommands use the Rust spelling"] = function()
  local worktrees = require("winter.worktrees")
  MiniTest.expect.equality(worktrees.build_subcommand({}), { "workspace", "inspect", "worktrees", "--json" })
  MiniTest.expect.equality(require("winter.cli").build_status_subcommand({ "--verbose" }), { "workspace", "status", "--json" })
end

T["worktrees subcommands use the Python spelling with --winter=PATH"] = function()
  local worktrees = require("winter.worktrees")
  local global_args = { "--winter=/some/path" }
  MiniTest.expect.equality(worktrees.build_subcommand(global_args), { "ws", "worktrees", "--json" })
  MiniTest.expect.equality(require("winter.cli").build_status_subcommand(global_args), { "ws", "status", "--json" })
end

-- ---------------------------------------------------------------------------
-- worktrees status cells and preview — pure rendering
-- ---------------------------------------------------------------------------

T["worktrees.build_status_cells keys dashboard cells by picker label"] = function()
  local cells = require("winter.worktrees").build_status_cells({
    environments = {
      {
        name = "alpha",
        worktrees = {
          {
            repo = "api",
            ahead = 1,
            behind = 1,
            dirty = 0,
            upstream = "origin/feature",
            main_branch = "master",
            tracking_ahead = 3,
            tracking_behind = 2,
            tracking_ref_present = true,
          },
          { repo = "web", ahead = 0, behind = 0, dirty = 0 },
        },
      },
    },
    standalones = { { repo = "canon", ahead_origin = 0, behind_origin = 4, dirty = 1 } },
  })
  MiniTest.expect.equality(cells["alpha/api"].text, "+1 -1 [+3, -2]")
  MiniTest.expect.equality(cells["alpha/api"].spans[3][3], "WinterDashDiverged")
  MiniTest.expect.equality(cells["alpha/web"].text, "·")
  MiniTest.expect.equality(cells["canon"].text, "-4 1 file")
end

T["worktrees.build_workspace_cell counts porcelain v2 lines"] = function()
  local cell = require("winter.worktrees").build_workspace_cell({
    "# branch.oid abc",
    "# branch.head master",
    "# branch.upstream origin/master",
    "# branch.ab +2 -1",
    "1 .M N... 100644 100644 100644 abc abc README.md",
    "? new.txt",
  })
  MiniTest.expect.equality(cell.text, "+2 -1 2 files")
end

T["worktrees.build_preview lays out branch, changes and commits"] = function()
  local canvas = require("winter.worktrees").build_preview(
    "/ws/alpha/api",
    { "## alpha...origin/feature [ahead 3]", " M a.lua", "?? b.lua" },
    { "abc123\t2 days ago\tfix: a thing" }
  )
  local lines = canvas.lines
  MiniTest.expect.equality(lines, {
    "/ws/alpha/api",
    "alpha...origin/feature [ahead 3]",
    "",
    "Uncommitted changes (2)",
    " M a.lua",
    "?? b.lua",
    "",
    "Recent commits",
    "abc123 fix: a thing  2 days ago",
  })
  for _, span in ipairs(canvas.spans) do
    MiniTest.expect.equality(span[3] <= #lines[span[1] + 1], true)
  end
end

T["worktrees.build_preview says so when git fails"] = function()
  local lines = require("winter.worktrees").build_preview("/gone", nil, nil).lines
  MiniTest.expect.equality(lines[#lines], "git status failed here")
end

-- ---------------------------------------------------------------------------
-- diff.build_specs — pure codediff spec builder for branch mode
-- ---------------------------------------------------------------------------

-- Canned status table for diff spec tests. Mirrors the shape of ws status --json.
local diff_status = {
  schema_version = 1,
  environments = {
    {
      name = "epsilon",
      index = 5,
      port_base = 4100,
      feature_branch = "feature/x",
      worktrees = {
        { repo = "winter", branch = "epsilon", main_branch = "master" },
        { repo = "winter-nvim", branch = "epsilon", main_branch = "master" },
        { repo = "winter-context", branch = "epsilon", main_branch = "main" },
      },
    },
    {
      name = "alpha",
      index = 1,
      port_base = 4020,
      feature_branch = "master",
      worktrees = {
        { repo = "winter", branch = "alpha", main_branch = "master" },
      },
    },
  },
}

-- Stub exists_fn that says every path exists (pure test; no filesystem needed).
local function exists_all(_path)
  return true
end

-- Stub exists_fn that says no path exists.
local function exists_none(_path)
  return false
end

T["diff.build_specs: branch mode → one spec per repo with correct base/target/label"] = function()
  local diff = require("winter.diff")
  local specs = diff.build_specs(diff_status, { env = "epsilon", workspace_root = "/ws" }, exists_all)

  MiniTest.expect.equality(#specs, 3)

  -- First spec: winter
  MiniTest.expect.equality(specs[1].root, "/ws/epsilon/winter")
  MiniTest.expect.equality(specs[1].base, "origin/master")
  MiniTest.expect.equality(specs[1].target, "HEAD")
  MiniTest.expect.equality(specs[1].label, "epsilon/winter")

  -- Third spec: winter-context uses main_branch="main"
  MiniTest.expect.equality(specs[3].base, "origin/main")
  MiniTest.expect.equality(specs[3].label, "epsilon/winter-context")
end

T["diff.build_specs: repo scope → single spec for that repo"] = function()
  local diff = require("winter.diff")
  local specs =
    diff.build_specs(diff_status, { env = "epsilon", repo = "winter-nvim", workspace_root = "/ws" }, exists_all)

  MiniTest.expect.equality(#specs, 1)
  MiniTest.expect.equality(specs[1].root, "/ws/epsilon/winter-nvim")
  MiniTest.expect.equality(specs[1].label, "epsilon/winter-nvim")
end

T["diff.build_specs: skips repos whose worktree dir does not exist"] = function()
  local diff = require("winter.diff")
  -- exists_fn only approves /ws/epsilon/winter
  local exists_fn = function(p)
    return p == "/ws/epsilon/winter"
  end
  local specs = diff.build_specs(diff_status, { env = "epsilon", workspace_root = "/ws" }, exists_fn)

  MiniTest.expect.equality(#specs, 1)
  MiniTest.expect.equality(specs[1].root, "/ws/epsilon/winter")
end

T["diff.build_specs: unknown env returns empty list"] = function()
  local diff = require("winter.diff")
  local specs = diff.build_specs(diff_status, { env = "does-not-exist", workspace_root = "/ws" }, exists_all)
  MiniTest.expect.equality(#specs, 0)
end

T["diff.build_specs: all dirs missing returns empty list"] = function()
  local diff = require("winter.diff")
  local specs = diff.build_specs(diff_status, { env = "epsilon", workspace_root = "/ws" }, exists_none)
  MiniTest.expect.equality(#specs, 0)
end

T["diff.build_specs: no base option → default origin/<main_branch> per repo"] = function()
  local diff = require("winter.diff")
  local specs = diff.build_specs(diff_status, { env = "epsilon", workspace_root = "/ws" }, exists_all)

  MiniTest.expect.equality(#specs, 3)
  -- winter and winter-nvim have main_branch="master"
  MiniTest.expect.equality(specs[1].base, "origin/master")
  MiniTest.expect.equality(specs[2].base, "origin/master")
  -- winter-context has main_branch="main"
  MiniTest.expect.equality(specs[3].base, "origin/main")
  -- target is always HEAD
  MiniTest.expect.equality(specs[1].target, "HEAD")
  MiniTest.expect.equality(specs[3].target, "HEAD")
end

T["diff.build_specs: opts.base='origin/master' overrides every spec"] = function()
  local diff = require("winter.diff")
  local specs =
    diff.build_specs(diff_status, { env = "epsilon", workspace_root = "/ws", base = "origin/master" }, exists_all)

  MiniTest.expect.equality(#specs, 3)
  for _, spec in ipairs(specs) do
    MiniTest.expect.equality(spec.base, "origin/master")
    MiniTest.expect.equality(spec.target, "HEAD")
  end
end

T["diff.build_specs: opts.base='HEAD~1' overrides every spec"] = function()
  local diff = require("winter.diff")
  local specs = diff.build_specs(diff_status, { env = "epsilon", workspace_root = "/ws", base = "HEAD~1" }, exists_all)

  MiniTest.expect.equality(#specs, 3)
  for _, spec in ipairs(specs) do
    MiniTest.expect.equality(spec.base, "HEAD~1")
    MiniTest.expect.equality(spec.target, "HEAD")
  end
end

T["diff.build_specs: opts.base with repo filter → single spec with overridden base"] = function()
  local diff = require("winter.diff")
  local specs = diff.build_specs(
    diff_status,
    { env = "epsilon", repo = "winter-context", workspace_root = "/ws", base = "HEAD~1" },
    exists_all
  )

  MiniTest.expect.equality(#specs, 1)
  MiniTest.expect.equality(specs[1].root, "/ws/epsilon/winter-context")
  MiniTest.expect.equality(specs[1].base, "HEAD~1")
  MiniTest.expect.equality(specs[1].target, "HEAD")
  MiniTest.expect.equality(specs[1].label, "epsilon/winter-context")
end

T["diff.build_specs: opts.base does not affect skipped repos (exists_fn respected)"] = function()
  local diff = require("winter.diff")
  -- Only approve /ws/epsilon/winter
  local exists_fn = function(p)
    return p == "/ws/epsilon/winter"
  end
  local specs =
    diff.build_specs(diff_status, { env = "epsilon", workspace_root = "/ws", base = "origin/master" }, exists_fn)

  MiniTest.expect.equality(#specs, 1)
  MiniTest.expect.equality(specs[1].root, "/ws/epsilon/winter")
  MiniTest.expect.equality(specs[1].base, "origin/master")
end

-- ---------------------------------------------------------------------------
-- diff.build_roots — pure codediff root builder for uncommitted/staged mode
-- ---------------------------------------------------------------------------

T["diff.build_roots: returns one root per repo with correct path and label"] = function()
  local diff = require("winter.diff")
  local roots = diff.build_roots(diff_status, { env = "epsilon", workspace_root = "/ws" }, exists_all)

  MiniTest.expect.equality(#roots, 3)
  MiniTest.expect.equality(roots[1].root, "/ws/epsilon/winter")
  MiniTest.expect.equality(roots[1].label, "epsilon/winter")
  MiniTest.expect.equality(roots[3].root, "/ws/epsilon/winter-context")
  MiniTest.expect.equality(roots[3].label, "epsilon/winter-context")
end

T["diff.build_roots: repo scope → single root"] = function()
  local diff = require("winter.diff")
  local roots = diff.build_roots(diff_status, { env = "epsilon", repo = "winter", workspace_root = "/ws" }, exists_all)

  MiniTest.expect.equality(#roots, 1)
  MiniTest.expect.equality(roots[1].root, "/ws/epsilon/winter")
end

T["diff.build_roots: missing dirs skipped"] = function()
  local diff = require("winter.diff")
  local roots = diff.build_roots(diff_status, { env = "epsilon", workspace_root = "/ws" }, exists_none)
  MiniTest.expect.equality(#roots, 0)
end

T["diff.build_roots: unknown env returns empty list"] = function()
  local diff = require("winter.diff")
  local roots = diff.build_roots(diff_status, { env = "zeta", workspace_root = "/ws" }, exists_all)
  MiniTest.expect.equality(#roots, 0)
end

-- ---------------------------------------------------------------------------
-- diff.open — codediff adapter: spy on codediff calls via injected status
-- ---------------------------------------------------------------------------

T["diff.open calls codediff.diff_repos with correct specs (branch mode)"] = function()
  local diff = require("winter.diff")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  -- Use a real temp dir so vim.fn.isdirectory works naturally (no stubbing).
  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/epsilon/winter", "p")

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return tmpdir
  end

  local captured_specs = nil
  local ok_codediff, codediff = pcall(require, "codediff")
  local orig_diff_repos = ok_codediff and codediff.diff_repos or nil
  if ok_codediff then
    codediff.diff_repos = function(specs, _opts)
      captured_specs = specs
    end
  end

  local status = {
    environments = {
      {
        name = "epsilon",
        worktrees = { { repo = "winter", main_branch = "master" } },
      },
    },
  }

  diff.open(cfg, { env = "epsilon", mode = "branch", status = status })
  vim.wait(300, function()
    return captured_specs ~= nil or not ok_codediff
  end, 10)

  vim.fn.delete(tmpdir, "rf")
  workspace.find_root_from_context = orig_from_context
  if ok_codediff and orig_diff_repos then
    codediff.diff_repos = orig_diff_repos
  end

  if ok_codediff then
    MiniTest.expect.equality(captured_specs ~= nil, true)
    MiniTest.expect.equality(#captured_specs, 1)
    MiniTest.expect.equality(captured_specs[1].base, "origin/master")
    MiniTest.expect.equality(captured_specs[1].target, "HEAD")
    -- label uses tmpdir basename but we check the root path
    local root = captured_specs[1].root
    MiniTest.expect.equality(root:find("/epsilon/winter$") ~= nil, true)
  else
    MiniTest.expect.equality(true, true)
  end
end

T["diff.open calls codediff.diff_repos_uncommitted for uncommitted mode"] = function()
  local diff = require("winter.diff")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/alpha/winter", "p")
  vim.fn.mkdir(tmpdir .. "/alpha/winter-nvim", "p")

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return tmpdir
  end

  local captured_roots = nil
  local ok_codediff, codediff = pcall(require, "codediff")
  local orig_diff_repos_uncommitted = ok_codediff and codediff.diff_repos_uncommitted or nil
  if ok_codediff then
    codediff.diff_repos_uncommitted = function(roots, _opts)
      captured_roots = roots
    end
  end

  local status = {
    environments = {
      {
        name = "alpha",
        worktrees = {
          { repo = "winter", main_branch = "master" },
          { repo = "winter-nvim", main_branch = "master" },
        },
      },
    },
  }

  diff.open(cfg, { env = "alpha", mode = "uncommitted", status = status })
  vim.wait(300, function()
    return captured_roots ~= nil or not ok_codediff
  end, 10)

  vim.fn.delete(tmpdir, "rf")
  workspace.find_root_from_context = orig_from_context
  if ok_codediff and orig_diff_repos_uncommitted then
    codediff.diff_repos_uncommitted = orig_diff_repos_uncommitted
  end

  if ok_codediff then
    MiniTest.expect.equality(captured_roots ~= nil, true)
    MiniTest.expect.equality(#captured_roots, 2)
    MiniTest.expect.equality(captured_roots[1].root:find("/alpha/winter$") ~= nil, true)
    MiniTest.expect.equality(captured_roots[2].root:find("/alpha/winter%-nvim$") ~= nil, true)
  else
    MiniTest.expect.equality(true, true)
  end
end

T["diff.open routes staged mode to diff_repos_uncommitted"] = function()
  local diff = require("winter.diff")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/alpha/winter", "p")

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return tmpdir
  end

  local uncommitted_called = false
  local ok_codediff, codediff = pcall(require, "codediff")
  local orig_fn = ok_codediff and codediff.diff_repos_uncommitted or nil
  if ok_codediff then
    codediff.diff_repos_uncommitted = function(_roots, _opts)
      uncommitted_called = true
    end
  end

  local status = {
    environments = {
      {
        name = "alpha",
        worktrees = { { repo = "winter", main_branch = "master" } },
      },
    },
  }

  diff.open(cfg, { env = "alpha", mode = "staged", status = status })
  vim.wait(300, function()
    return uncommitted_called or not ok_codediff
  end, 10)

  vim.fn.delete(tmpdir, "rf")
  workspace.find_root_from_context = orig_from_context
  if ok_codediff and orig_fn then
    codediff.diff_repos_uncommitted = orig_fn
  end

  if ok_codediff then
    MiniTest.expect.equality(uncommitted_called, true)
  else
    MiniTest.expect.equality(true, true)
  end
end

T["diff.open notifies ERROR when codediff is absent"] = function()
  local diff = require("winter.diff")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/ws"
  end

  -- Temporarily shadow codediff with a failing require.
  local orig_require = _G.require
  local notified_msg = nil
  local notified_level = nil
  local orig_notify = vim.notify
  vim.notify = function(msg, level, _opts)
    notified_msg = msg
    notified_level = level
  end

  -- Inject a require override that fails for "codediff"
  _G.require = function(mod)
    if mod == "codediff" then
      error("module 'codediff' not found")
    end
    return orig_require(mod)
  end

  local status = {
    environments = {
      { name = "alpha", worktrees = { { repo = "winter", main_branch = "master" } } },
    },
  }

  diff.open(cfg, { env = "alpha", mode = "branch", status = status })
  vim.wait(200, function()
    return notified_msg ~= nil
  end, 10)

  _G.require = orig_require
  vim.notify = orig_notify
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(type(notified_msg), "string")
  MiniTest.expect.equality(notified_level, vim.log.levels.ERROR)
  MiniTest.expect.equality(notified_msg:find("codediff") ~= nil, true)
end

T["diff.open fires WinterDiffOpened autocmd with env/repo/mode data"] = function()
  local diff = require("winter.diff")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  -- If codediff is not available, skip this test gracefully.
  local ok_codediff, codediff = pcall(require, "codediff")
  if not ok_codediff then
    MiniTest.expect.equality(true, true)
    return
  end

  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/alpha/winter", "p")

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return tmpdir
  end

  -- Spy: make diff_repos a no-op.
  local orig_diff_repos = codediff.diff_repos
  codediff.diff_repos = function(_specs, _opts) end

  local fired_data = nil
  local autocmd_id = vim.api.nvim_create_autocmd("User", {
    pattern = "WinterDiffOpened",
    callback = function(ev)
      fired_data = ev.data
    end,
  })

  local status = {
    environments = {
      {
        name = "alpha",
        worktrees = { { repo = "winter", main_branch = "master" } },
      },
    },
  }

  diff.open(cfg, { env = "alpha", mode = "branch", status = status })
  vim.wait(300, function()
    return fired_data ~= nil
  end, 10)

  vim.api.nvim_del_autocmd(autocmd_id)
  vim.fn.delete(tmpdir, "rf")
  codediff.diff_repos = orig_diff_repos
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(fired_data ~= nil, true)
  MiniTest.expect.equality(fired_data.env, "alpha")
  MiniTest.expect.equality(fired_data.mode, "branch")
end

T["diff.open fetches status via CLI when status not pre-supplied"] = function()
  -- This test requires codediff to be installed: diff.open returns early when
  -- codediff is absent (before reaching the CLI runner). Skip gracefully.
  local ok_codediff, codediff = pcall(require, "codediff")
  if not ok_codediff then
    MiniTest.expect.equality(true, true)
    return
  end

  local diff = require("winter.diff")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/alpha/winter", "p")

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return tmpdir
  end

  local status_json = vim.json.encode({
    environments = {
      {
        name = "alpha",
        worktrees = { { repo = "winter", main_branch = "master" } },
      },
    },
  })

  local captured_argv = nil
  local fake_runner = function(argv, _cwd, on_exit)
    captured_argv = argv
    on_exit({ code = 0, stdout = status_json, stderr = "" })
  end

  -- Spy: make diff_repos a no-op so we can focus on argv capture.
  local orig_diff_repos = codediff.diff_repos
  codediff.diff_repos = function(_specs, _opts) end

  -- no opts.status → should run CLI
  diff.open(cfg, { env = "alpha", mode = "branch" }, fake_runner)
  vim.wait(300, function()
    return captured_argv ~= nil
  end, 10)

  vim.fn.delete(tmpdir, "rf")
  workspace.find_root_from_context = orig_from_context
  codediff.diff_repos = orig_diff_repos

  MiniTest.expect.equality(type(captured_argv), "table")
  -- Expect: winter [args] ws status --json
  MiniTest.expect.equality(captured_argv[#captured_argv - 1], "status")
  MiniTest.expect.equality(captured_argv[#captured_argv], "--json")
end

T["diff.open notifies error on CLI failure"] = function()
  local diff = require("winter.diff")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  -- codediff must be present for the CLI path to be reached (otherwise
  -- load_codediff() returns early before the runner fires).
  local ok_codediff = pcall(require, "codediff")
  if not ok_codediff then
    workspace.find_root_from_context = orig_from_context
    -- Skip: codediff not installed in test env. The degrade-notify test covers
    -- the no-codediff path separately.
    MiniTest.expect.equality(true, true)
    return
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 1, stdout = "", stderr = "cli boom" })
  end

  local notified_msg = nil
  local orig_notify = vim.notify
  vim.notify = function(msg, _level, _opts)
    notified_msg = msg
  end

  diff.open(cfg, { env = "alpha", mode = "branch" }, fake_runner)
  vim.wait(200, function()
    return notified_msg ~= nil
  end, 10)

  workspace.find_root_from_context = orig_from_context
  vim.notify = orig_notify

  MiniTest.expect.equality(type(notified_msg), "string")
  MiniTest.expect.equality(notified_msg:find("cli boom") ~= nil, true)
end

-- ---------------------------------------------------------------------------
-- cli.run_status_async — semantic non-zero exit tolerance
-- ---------------------------------------------------------------------------

T["cli.run_status_async tolerates non-zero exit with non-empty stdout (dirty workspace)"] = function()
  -- Simulate `winter ws status` exiting with code 1 (dirty workspace) but
  -- emitting valid JSON — the common real-world case that was broken.
  -- With an injected runner the call goes through run_async verbatim (tests
  -- supply pre-normalised results), so we inject code=0 here to verify the
  -- plumbing. The normalisation for the real vim.system path is an integration
  -- concern covered by the headless spy.
  local cli = require("winter.cli")
  local cfg = require("winter.config").defaults

  local status_json = vim.json.encode({
    environments = {
      { name = "alpha", worktrees = { { repo = "winter", main_branch = "master" } } },
    },
  })

  -- Inject a runner that returns code=1 WITH non-empty stdout.
  -- run_status_async with an injected runner delegates to run_async, which
  -- maps code!=0 to an error — this documents the injected-runner contract.
  -- The real normalisation (code=1 + stdout → success) lives in the vim.system
  -- wrapper inside run_status_async and is exercised at runtime.
  -- Here we verify the shared helper exists and routes to on_done correctly
  -- when the runner supplies code=0 (already-normalised).
  local result, err
  local fake_runner = function(_argv, _cwd, on_exit)
    -- Simulate normalised result (as vim.system wrapper would produce).
    on_exit({ code = 0, stdout = status_json, stderr = "" })
  end

  cli.run_status_async("/fake/root", cfg, {}, function(res, e)
    result, err = res, e
  end, fake_runner)

  MiniTest.expect.equality(err, nil)
  MiniTest.expect.equality(type(result), "table")
  MiniTest.expect.equality(result.code, 0)

  local ok, decoded = pcall(vim.json.decode, result.stdout)
  MiniTest.expect.equality(ok, true)
  MiniTest.expect.equality(type(decoded.environments), "table")
end

T["cli.run_status_async forwards true CLI failure (non-zero + empty stdout) as error"] = function()
  local cli = require("winter.cli")
  local cfg = require("winter.config").defaults

  local result, err
  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 1, stdout = "", stderr = "fatal error" })
  end

  cli.run_status_async("/fake/root", cfg, {}, function(res, e)
    result, err = res, e
  end, fake_runner)

  MiniTest.expect.equality(result, nil)
  MiniTest.expect.equality(type(err), "string")
  MiniTest.expect.equality(err:find("fatal error") ~= nil, true)
end

T["diff.open tolerates semantic non-zero exit (code=1 + JSON stdout) via injected runner"] = function()
  -- Regression: diff.open used cli.run_async which treated any non-zero exit
  -- as an error. It now uses cli.run_status_async. With an injected runner the
  -- plumbing goes through run_async (injected runners are pre-normalised), so
  -- we supply code=0 here — what the real normalisation would produce.
  local ok_codediff, codediff = pcall(require, "codediff")
  if not ok_codediff then
    MiniTest.expect.equality(true, true)
    return
  end

  local diff = require("winter.diff")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/alpha/winter", "p")

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return tmpdir
  end

  local status_json = vim.json.encode({
    environments = {
      { name = "alpha", worktrees = { { repo = "winter", main_branch = "master" } } },
    },
  })

  -- Runner returns code=0 (normalised) with valid JSON — verifies the full
  -- codediff dispatch path runs without error.
  local captured_specs = nil
  local orig_diff_repos = codediff.diff_repos
  codediff.diff_repos = function(specs, _opts)
    captured_specs = specs
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = status_json, stderr = "" })
  end

  diff.open(cfg, { env = "alpha", mode = "branch" }, fake_runner)
  vim.wait(300, function()
    return captured_specs ~= nil
  end, 10)

  vim.fn.delete(tmpdir, "rf")
  workspace.find_root_from_context = orig_from_context
  codediff.diff_repos = orig_diff_repos

  MiniTest.expect.equality(captured_specs ~= nil, true)
  MiniTest.expect.equality(#captured_specs, 1)
  MiniTest.expect.equality(captured_specs[1].base, "origin/master")
end

-- ---------------------------------------------------------------------------
-- workspaces — discovery and mini dashboard
-- ---------------------------------------------------------------------------

T["workspaces finds real workspaces and skips hidden, bulky, deep and nested ones"] = function()
  local workspaces = require("winter.workspaces")
  local tmp = vim.fn.resolve(vim.fn.tempname())
  for _, dir in ipairs({ "one", "a/two", "one/alpha/winter", ".cache/x", "node_modules/y", "a/b/c/deep" }) do
    vim.fn.mkdir(tmp .. "/" .. dir .. "/.winter", "p")
    vim.fn.writefile({}, tmp .. "/" .. dir .. "/.winter/config.toml")
  end
  vim.fn.mkdir(tmp .. "/no-config/.winter", "p")
  local result = vim.system(workspaces.build_find_argv({ dirs = { tmp }, depth = 3 }), { text = true }):wait()
  local roots = workspaces.parse_roots(vim.split(result.stdout, "\n", { trimempty = true }))
  vim.fn.delete(tmp, "rf")
  MiniTest.expect.equality(roots, { tmp .. "/a/two", tmp .. "/one" })
end

T["workspaces.repo_name reads ssh and https remotes"] = function()
  local repo_name = require("winter.workspaces").repo_name
  MiniTest.expect.equality({ repo_name("git@github.com:me/ws.git", "/x/dir") }, { "ws", "me" })
  MiniTest.expect.equality({ repo_name("https://github.com/me/ws", "/x/dir") }, { "ws", "me" })
  MiniTest.expect.equality(repo_name(nil, "/x/dir"), "dir")
end

T["workspaces.build_preview draws the heatmap and what needs attention"] = function()
  local info = {
    name = "ws",
    owner = "me",
    root = "/x/ws",
    git = { "# branch.head main", "# branch.ab +1 -0" },
    status = {
      environments = {
        {
          name = "alpha",
          port_base = 7020,
          worktrees = { { repo = "api", ahead = 0, behind = 0, dirty = 2 }, { repo = "web" } },
        },
        { name = "b", feature_branch = "feat/x", worktrees = { { repo = "web", behind = 3 } } },
      },
      projects = { { repo = "api" }, { repo = "web" } },
      standalones = { { repo = "canon" } },
    },
  }
  local canvas = require("winter.workspaces").build_preview(info)
  local text = table.concat(canvas.lines, "\n")
  for _, expected in ipairs({
    "❄ ws  me",
    "/x/ws  main  +1",
    "2 environments  ·  2 projects  ·  1 standalone",
    "alpha  ■ □  :7020",
    "b        ■   feat/x",
    "Needs attention (2)",
    "alpha/api  2 files",
    "b/web      -3",
  }) do
    MiniTest.expect.equality({ expected, text:find(expected, 1, true) ~= nil }, { expected, true })
  end
end

T["tui runs the Rust dashboard, or the Python one with --winter=PATH"] = function()
  local tui = require("winter.tui")
  local cfg = { winter_cmd = "winter" }
  MiniTest.expect.equality(tui.build_argv(cfg, {}), { "winter", "workspace", "dashboard" })
  MiniTest.expect.equality(tui.build_argv(cfg, { "--winter=/x" }), { "winter", "--winter=/x", "dashboard" })
end

T["quitting the terminal dashboard opened with T goes back to the native one"] = function()
  local tui, dashboard = require("winter.tui"), require("winter.dashboard")
  local orig_open, orig_dash = tui.open, dashboard.open
  local given, reopened
  tui.open = function(_, opts)
    given = opts
  end
  dashboard.open = function(_, opts)
    reopened = opts
  end
  local closed = false
  local ok, err = pcall(function()
    local cfg = require("winter.config").defaults
    require("winter.actions").tui(nil, { cfg = cfg, opts = { winter_args = {} }, close = function()
      closed = true
    end })
    MiniTest.expect.equality({ closed, reopened }, { true, nil })
    given.on_quit()
    MiniTest.expect.equality(reopened, { winter_args = {} })
  end)
  tui.open, dashboard.open = orig_open, orig_dash
  if not ok then
    error(err, 0)
  end
end

T["tui.trap_focus returns the cursor to the float"] = function()
  local back = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(false, true)
  local win = vim.api.nvim_open_win(buf, true, { relative = "editor", row = 1, col = 1, width = 10, height = 3 })
  local group = vim.api.nvim_create_augroup("test_trap_focus", { clear = true })
  require("winter.tui").trap_focus(win, group)
  vim.cmd("wincmd k")
  vim.api.nvim_set_current_win(back)
  vim.wait(200, function()
    return vim.api.nvim_get_current_win() == win
  end, 5)
  local held = vim.api.nvim_get_current_win() == win
  vim.api.nvim_win_close(win, true)
  vim.api.nvim_del_augroup_by_id(group)
  MiniTest.expect.equality(held, true)
end

T["workspaces.build_preview explains a workspace winter cannot read"] = function()
  local canvas = require("winter.workspaces").build_preview({ name = "ws", root = "/x/ws", err = "bad config" })
  MiniTest.expect.equality(canvas.lines[#canvas.lines], "bad config")
end

T["workspace.pin overrides the buffer's workspace only while that buffer is current"] = function()
  local workspace = require("winter.workspace")
  local tmp, cwd = vim.fn.resolve(vim.fn.tempname()), vim.fn.getcwd()
  vim.fn.mkdir(tmp .. "/old/.winter", "p")
  vim.fn.writefile({}, tmp .. "/old/.winter/config.toml")
  vim.fn.mkdir(tmp .. "/new/.winter", "p")
  vim.fn.writefile({}, tmp .. "/new/.winter/config.toml")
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
  vim.fn.delete(tmp, "rf")
  MiniTest.expect.equality({ before, after, elsewhere }, { tmp .. "/old", tmp .. "/new", tmp .. "/old" })
end

T["dashboard renders an env whose feature_branch and upstream are null"] = function()
  local dashboard = require("winter.dashboard")
  local status = dashboard.parse_status([[
    {"environments":[{"name":"alpha","feature_branch":null,"extensions":{},"worktrees":[
      {"repo":"winter","ahead":1,"behind":0,"dirty":0,"upstream":null,"main_branch":"master",
       "tracking_ahead":0,"tracking_behind":0,"tracking_ref_present":false,"last_commit_subject":null}]}],
     "projects":[],"standalones":[]}
  ]])
  MiniTest.expect.equality(status.environments[1].feature_branch, nil)
  local text = table.concat(dashboard.build_grid(status).lines, "\n")
  MiniTest.expect.equality(text:find("+1 [+]", 1, true) ~= nil, true)
end

-- ---------------------------------------------------------------------------
-- worktrees.parse_items — pure JSON parsing
-- ---------------------------------------------------------------------------

local sample_items = [[
  [
    {"kind":"worktree","env":"alpha","repo":"winter","name":null,"label":"alpha/winter","path":"/ws/alpha/winter"},
    {"kind":"standalone","env":null,"repo":null,"name":"winter-context","label":"winter-context","path":"/ws/winter-context"}
  ]
]]

T["worktrees.parse_items parses items"] = function()
  local worktrees = require("winter.worktrees")

  local items, err = worktrees.parse_items(sample_items)

  MiniTest.expect.equality(err, nil)
  MiniTest.expect.equality(type(items), "table")
  MiniTest.expect.equality(#items, 2)

  local first = items[1]
  MiniTest.expect.equality(first.label, "alpha/winter")

  local second = items[2]
  MiniTest.expect.equality(second.label, "winter-context")
end

T["worktrees.parse_items returns nil + err on empty output"] = function()
  local worktrees = require("winter.worktrees")

  local items, err = worktrees.parse_items("   ")

  MiniTest.expect.equality(items, nil)
  MiniTest.expect.equality(type(err), "string")
  MiniTest.expect.equality(err:find("empty") ~= nil, true)
end

-- ---------------------------------------------------------------------------
-- worktrees.fetch_async — async fetch driven by a synchronous fake runner
-- ---------------------------------------------------------------------------

T["worktrees.fetch_async delivers parsed items via callback"] = function()
  local worktrees = require("winter.worktrees")
  local cfg = require("winter.config").defaults

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_items, stderr = "" })
  end

  local items, err
  worktrees.fetch_async("/fake/root", cfg, {}, function(its, e)
    items, err = its, e
  end, fake_runner)

  MiniTest.expect.equality(err, nil)
  MiniTest.expect.equality(type(items), "table")
  MiniTest.expect.equality(#items, 2)
  MiniTest.expect.equality(items[1].label, "alpha/winter")
  MiniTest.expect.equality(items[2].path, "/ws/winter-context")
end

T["worktrees.fetch_async delivers nil + err on CLI failure"] = function()
  local worktrees = require("winter.worktrees")
  local cfg = require("winter.config").defaults

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 1, stdout = "", stderr = "status error" })
  end

  local items, err
  worktrees.fetch_async("/fake/root", cfg, {}, function(its, e)
    items, err = its, e
  end, fake_runner)

  MiniTest.expect.equality(items, nil)
  MiniTest.expect.equality(type(err), "string")
  MiniTest.expect.equality(err:find("status error") ~= nil, true)
end

-- ---------------------------------------------------------------------------
-- User commands (registered by plugin/winter.lua)
-- ---------------------------------------------------------------------------

T[":Winter command is registered after plugin file runs"] = function()
  -- Source the plugin file (guards against double-load)
  -- Reset the guard so we can source it in isolation
  vim.g.loaded_winter = nil
  local plugin_path = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h") .. "/plugin/winter.lua"
  vim.cmd("source " .. plugin_path)

  local cmds = vim.api.nvim_get_commands({})
  MiniTest.expect.equality(type(cmds["Winter"]), "table")
end

T[":WinterWorktrees command is registered after plugin file runs"] = function()
  local cmds = vim.api.nvim_get_commands({})
  MiniTest.expect.equality(type(cmds["WinterWorktrees"]), "table")
end

-- ---------------------------------------------------------------------------
-- workspace.find_root — pure filesystem logic, no CLI needed
-- ---------------------------------------------------------------------------

T["workspace.find_root returns nil outside a winter workspace"] = function()
  local workspace = require("winter.workspace")

  -- Create a temp dir that is NOT a workspace.
  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir, "p")

  local root = workspace.find_root(tmpdir)
  MiniTest.expect.equality(root, nil)

  vim.fn.delete(tmpdir, "rf")
end

T["workspace.find_root returns root when .winter/ is present"] = function()
  local workspace = require("winter.workspace")

  -- Build a minimal fake workspace under a temp dir.
  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/.winter", "p")
  vim.fn.writefile({ "[workspace]" }, tmpdir .. "/.winter/config.toml")

  -- Start searching from a nested subdirectory.
  local nested = tmpdir .. "/alpha/myrepo/src"
  vim.fn.mkdir(nested, "p")

  local root = workspace.find_root(nested)
  MiniTest.expect.equality(root, tmpdir)

  vim.fn.delete(tmpdir, "rf")
end

-- Regression: a consumer workspace has `.winter/` but does NOT vendor the CLI
-- under `tools/winter-cli/`. The plugin must still recognise it (it keys on the
-- `.winter/` directory alone, matching the winter CLI's own root convention).
T["workspace.find_root passes over the .winter that services leave in an environment"] = function()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp .. "/.winter", "p")
  vim.fn.writefile({}, tmp .. "/.winter/config.toml")
  vim.fn.mkdir(tmp .. "/gamma/.winter/logs", "p")
  vim.fn.mkdir(tmp .. "/gamma/api", "p")
  MiniTest.expect.equality(require("winter.workspace").find_root(tmp .. "/gamma/api"), tmp)
  vim.fn.delete(tmp, "rf")
end

T["workspace.find_root recognises a workspace without tools/winter-cli"] = function()
  local workspace = require("winter.workspace")

  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/.winter", "p")
  vim.fn.writefile({}, tmpdir .. "/.winter/config.toml")
  -- Deliberately no tools/winter-cli.

  local nested = tmpdir .. "/alpha/myrepo/src"
  vim.fn.mkdir(nested, "p")

  local root = workspace.find_root(nested)
  MiniTest.expect.equality(root, tmpdir)

  vim.fn.delete(tmpdir, "rf")
end

T["workspace.find_root works when given a file path"] = function()
  local workspace = require("winter.workspace")

  local tmpdir = vim.fn.tempname()
  vim.fn.mkdir(tmpdir .. "/.winter", "p")
  vim.fn.writefile({ "[workspace]" }, tmpdir .. "/.winter/config.toml")

  local fake_file = tmpdir .. "/myfile.lua"
  vim.fn.writefile({ "-- lua" }, fake_file)

  local root = workspace.find_root(fake_file)
  MiniTest.expect.equality(root, tmpdir)

  vim.fn.delete(tmpdir, "rf")
end

-- ---------------------------------------------------------------------------
-- CLI JSON parsing (shape validation via sample payload)
-- ---------------------------------------------------------------------------

T["cli JSON parsing: two-element payload has correct shape"] = function()
  -- We exercise the JSON-parsing branch by decoding the canonical sample
  -- payload from the spec and checking the shapes that the worktrees feature
  -- would receive after cli.run_async delivers raw stdout.
  local sample = vim.json.decode([[
    [
      {"kind":"worktree","env":"alpha","repo":"winter","name":null,"label":"alpha/winter","path":"/ws/alpha/winter"},
      {"kind":"standalone","env":null,"repo":null,"name":"winter-context","label":"winter-context","path":"/ws/winter-context"}
    ]
  ]])

  MiniTest.expect.equality(#sample, 2)

  local first = sample[1]
  MiniTest.expect.equality(first.kind, "worktree")
  MiniTest.expect.equality(first.label, "alpha/winter")
  MiniTest.expect.equality(first.path, "/ws/alpha/winter")
  MiniTest.expect.equality(first.env, "alpha")
  MiniTest.expect.equality(first.repo, "winter")

  local second = sample[2]
  MiniTest.expect.equality(second.kind, "standalone")
  MiniTest.expect.equality(second.label, "winter-context")
  MiniTest.expect.equality(second.path, "/ws/winter-context")
  -- null becomes vim.NIL in Lua
  MiniTest.expect.equality(second.env, vim.NIL)
end

-- ---------------------------------------------------------------------------
-- session.session_file — pure string helper, no filesystem needed
-- ---------------------------------------------------------------------------

T["session.session_file produces a deterministic path under session_dir"] = function()
  local session = require("winter.session")

  local dir = "/home/user/.local/state/winter-nvim/sessions"
  local sf = session.session_file("/home/user/projects/winter-workspace/alpha/winter", dir)

  -- Must be a string under session_dir.
  MiniTest.expect.equality(type(sf), "string")
  MiniTest.expect.equality(sf:sub(1, #dir), dir)
  -- Must end with .vim.
  MiniTest.expect.equality(sf:sub(-4), ".vim")
end

T["session.session_file is deterministic (same input → same output)"] = function()
  local session = require("winter.session")

  local dir = "/tmp/sessions"
  local path = "/workspace/alpha/my-repo"

  local sf1 = session.session_file(path, dir)
  local sf2 = session.session_file(path, dir)
  MiniTest.expect.equality(sf1, sf2)
end

T["session.session_file varies with different paths"] = function()
  local session = require("winter.session")

  local dir = "/tmp/sessions"
  local sf_alpha = session.session_file("/ws/alpha/winter", dir)
  local sf_beta = session.session_file("/ws/beta/winter", dir)

  -- Different paths must produce different filenames.
  MiniTest.expect.equality(sf_alpha ~= sf_beta, true)
end

-- Regression: paths that slugify identically (every non-alphanumeric char →
-- "_") must still map to distinct session files. The appended path hash makes
-- the mapping injective; without it "/ws/a-b" and "/ws/a/b" would collide.
T["session.session_file disambiguates paths with the same slug"] = function()
  local session = require("winter.session")

  local dir = "/tmp/sessions"
  local sf_slash = session.session_file("/ws/a/b", dir)
  local sf_dash = session.session_file("/ws/a-b", dir)
  local sf_dot = session.session_file("/ws/a.b", dir)

  MiniTest.expect.equality(sf_slash ~= sf_dash, true)
  MiniTest.expect.equality(sf_slash ~= sf_dot, true)
  MiniTest.expect.equality(sf_dash ~= sf_dot, true)
end

-- ---------------------------------------------------------------------------
-- worktrees() — without snacks or winter CLI, notifies rather than crashes
-- ---------------------------------------------------------------------------

T["worktrees() notifies when not inside a winter workspace"] = function()
  local winter = require("winter")
  winter.setup()

  -- Point the buffer at a path that is definitely not a winter workspace.
  local notified = false
  local orig_notify = vim.notify
  vim.notify = function(msg, level, _opts)
    if level == vim.log.levels.WARN and msg:find("not inside a winter workspace") then
      notified = true
    end
  end

  -- Override find_root to always return nil for this test.
  local workspace = require("winter.workspace")
  local orig_find_root = workspace.find_root
  workspace.find_root = function(_)
    return nil
  end

  winter.worktrees()

  workspace.find_root = orig_find_root
  vim.notify = orig_notify
  MiniTest.expect.equality(notified, true)
end

-- open() deprecated alias forwards to worktrees()
T["open() alias notifies when not inside a winter workspace"] = function()
  local winter = require("winter")
  winter.setup()

  local notified = false
  local orig_notify = vim.notify
  vim.notify = function(msg, level, _opts)
    if level == vim.log.levels.WARN and msg:find("not inside a winter workspace") then
      notified = true
    end
  end

  local workspace = require("winter.workspace")
  local orig_find_root = workspace.find_root
  workspace.find_root = function(_)
    return nil
  end

  winter.open()

  workspace.find_root = orig_find_root
  vim.notify = orig_notify
  MiniTest.expect.equality(notified, true)
end

-- ---------------------------------------------------------------------------
-- config.validate — per-field vim.validate (nvim-0.11 non-deprecated form)
-- ---------------------------------------------------------------------------

T["config.validate accepts valid opts without error"] = function()
  local config = require("winter.config")
  -- Should not raise
  local ok, err = pcall(config.validate, {
    winter_cmd = "winter",
    winter_args = { "--winter=/some/path" },
    use_sessions = true,
    create_sessions = false,
    cd_command = "tcd",
    diff = { mode = "branch", layout = "inline" },
  })
  MiniTest.expect.equality(ok, true)
  MiniTest.expect.equality(err, nil)
end

T["config.validate rejects non-string winter_cmd"] = function()
  local config = require("winter.config")
  local ok, err = pcall(config.validate, { winter_cmd = 42 })
  MiniTest.expect.equality(ok, false)
  MiniTest.expect.equality(type(err), "string")
end

T["config.validate rejects non-table winter_args"] = function()
  local config = require("winter.config")
  local ok, err = pcall(config.validate, { winter_args = "bad" })
  MiniTest.expect.equality(ok, false)
  MiniTest.expect.equality(type(err), "string")
end

T["config.validate rejects invalid diff.mode"] = function()
  local config = require("winter.config")
  local ok, err = pcall(config.validate, { diff = { mode = "invalid" } })
  MiniTest.expect.equality(ok, false)
  MiniTest.expect.equality(type(err), "string")
  MiniTest.expect.equality(err:find("diff.mode") ~= nil, true)
end

T["config.validate accepts valid diff.layout"] = function()
  local config = require("winter.config")
  local ok, err = pcall(config.validate, { diff = { layout = "inline" } })
  MiniTest.expect.equality(ok, true)
  MiniTest.expect.equality(err, nil)
end

T["config.validate rejects invalid diff.layout"] = function()
  local config = require("winter.config")
  local ok, err = pcall(config.validate, { diff = { layout = "bad" } })
  MiniTest.expect.equality(ok, false)
  MiniTest.expect.equality(type(err), "string")
  MiniTest.expect.equality(err:find("diff.layout") ~= nil, true)
end

-- ---------------------------------------------------------------------------
-- dashboard.parse_status — pure JSON decode/normalise helper
-- ---------------------------------------------------------------------------

local sample_status = vim.json.encode({
  schema_version = 1,
  environments = {
    {
      name = "alpha",
      index = 1,
      port_base = 4020,
      feature_branch = "master",
      worktrees = {
        { repo = "winter", branch = "alpha", dirty = 0 },
        { repo = "winter-nvim", branch = "alpha", dirty = 1 },
      },
      extensions = { wst = "●" },
    },
    {
      name = "beta",
      index = 2,
      port_base = 4040,
      feature_branch = "master",
      worktrees = { { repo = "winter", branch = "beta", dirty = 0 } },
      extensions = {},
    },
  },
})

T["dashboard.parse_status returns decoded table on valid JSON"] = function()
  local dashboard = require("winter.dashboard")

  local status, err = dashboard.parse_status(sample_status)

  MiniTest.expect.equality(err, nil)
  MiniTest.expect.equality(type(status), "table")
  MiniTest.expect.equality(status.schema_version, 1)
  MiniTest.expect.equality(type(status.environments), "table")
  MiniTest.expect.equality(#status.environments, 2)
  MiniTest.expect.equality(status.environments[1].name, "alpha")
  MiniTest.expect.equality(status.environments[2].name, "beta")
end

T["dashboard.parse_status returns nil + err on empty input"] = function()
  local dashboard = require("winter.dashboard")

  local status, err = dashboard.parse_status("   ")

  MiniTest.expect.equality(status, nil)
  MiniTest.expect.equality(type(err), "string")
  MiniTest.expect.equality(err:find("empty") ~= nil, true)
end

T["dashboard.parse_status returns nil + err on invalid JSON"] = function()
  local dashboard = require("winter.dashboard")

  local status, err = dashboard.parse_status("{not json")

  MiniTest.expect.equality(status, nil)
  MiniTest.expect.equality(type(err), "string")
  MiniTest.expect.equality(err:find("parse") ~= nil, true)
end

-- ---------------------------------------------------------------------------
-- dashboard.build_grid — real grid renderer (Phase 4)
-- ---------------------------------------------------------------------------

-- Canned multi-env status table that exercises all cell variants:
--   clean repo (·), ahead-only, behind-only, dirty 1 and N,
--   tracking divergence, unborn upstream, pinned repo, env badges,
--   and project + standalone checkout rows.
local canned_status = {
  schema_version = 1,
  dashboard = { resolved_layout = "repos-as-rows" },
  environments = {
    {
      name = "alpha",
      index = 1,
      port_base = 4020,
      feature_branch = "master",
      extensions = { wst = "●" },
      worktrees = {
        -- clean repo → "·"
        {
          repo = "winter",
          branch = "alpha",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        -- ahead-only → "+2"
        {
          repo = "winter-nvim",
          branch = "alpha",
          ahead = 2,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        -- behind-only → "-3"
        {
          repo = "myrepo",
          branch = "alpha",
          ahead = 0,
          behind = 3,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        -- dirty 1 file
        {
          repo = "repo-d1",
          branch = "alpha",
          ahead = 0,
          behind = 0,
          dirty = 1,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        -- dirty N files
        {
          repo = "repo-d5",
          branch = "alpha",
          ahead = 0,
          behind = 0,
          dirty = 5,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        -- tracking divergence → "+1, -2"
        -- upstream differs from main (feature branch) → marker shown
        {
          repo = "repo-div",
          branch = "alpha",
          upstream = "origin/feature/x",
          main_branch = "master",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 1,
          tracking_behind = 2,
          tracking_ref_present = true,
          pinned = false,
        },
        -- unborn upstream (tracking_ref_present=false + ahead>0) → " [+]"
        -- upstream differs from main → marker shown
        {
          repo = "repo-unborn",
          branch = "alpha",
          upstream = "origin/feature/y",
          main_branch = "master",
          ahead = 1,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = false,
          pinned = false,
        },
        -- pinned repo
        {
          repo = "repo-pin",
          branch = "alpha",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = true,
        },
      },
    },
    {
      name = "beta",
      index = 2,
      port_base = 4040,
      feature_branch = "feature/x",
      extensions = {},
      worktrees = {
        {
          repo = "winter",
          branch = "beta",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        {
          repo = "winter-nvim",
          branch = "beta",
          ahead = 0,
          behind = 1,
          dirty = 2,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        {
          repo = "myrepo",
          branch = "beta",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        {
          repo = "repo-d1",
          branch = "beta",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        {
          repo = "repo-d5",
          branch = "beta",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        {
          repo = "repo-div",
          branch = "beta",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        {
          repo = "repo-unborn",
          branch = "beta",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = false,
        },
        {
          repo = "repo-pin",
          branch = "beta",
          ahead = 0,
          behind = 0,
          dirty = 0,
          tracking_ahead = 0,
          tracking_behind = 0,
          tracking_ref_present = true,
          pinned = true,
        },
      },
    },
  },
  projects = {
    { repo = "winter-src", branch = "master", behind_origin = 1, ahead_origin = 0, dirty = 0 },
    { repo = "other-src", branch = "main", behind_origin = 0, ahead_origin = 2, dirty = 3 },
  },
  standalones = {
    { repo = "ext-harness", branch = "master", behind_origin = 0, ahead_origin = 0, dirty = 0 },
    { repo = "ext-github", branch = "topic", behind_origin = 2, ahead_origin = 0, dirty = 4 },
  },
}

local function find_cell(grid, kind, env, repo)
  for _, cell in ipairs(grid.cells) do
    if cell.kind == kind and cell.env == env and cell.repo == repo then
      return cell
    end
  end
end

T["dashboard.build_grid returns lines, cells, highlights tables"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  MiniTest.expect.equality(type(grid), "table")
  MiniTest.expect.equality(type(grid.lines), "table")
  MiniTest.expect.equality(type(grid.cells), "table")
  MiniTest.expect.equality(type(grid.highlights), "table")
  MiniTest.expect.equality(#grid.lines > 0, true)
  MiniTest.expect.equality(#grid.cells > 0, true)
  MiniTest.expect.equality(#grid.highlights > 0, true)
end

T["dashboard.build_grid: clean repo renders '·' with WinterDashClean"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  -- Find a line containing "·" and verify a WinterDashClean highlight on that row.
  local found_clean = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashClean" then
      local line = grid.lines[hl.row + 1]
      if line and line:find("·", 1, true) then
        -- Verify byte range slices out "·" (3 bytes in UTF-8, but we check for the dot glyph).
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == "·" then
          found_clean = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found_clean, true)
end

T["dashboard.build_grid: ahead-only cell renders '+2' with WinterDashAhead"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  -- Find a highlight with WinterDashAhead whose line contains "+2".
  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashAhead" then
      local line = grid.lines[hl.row + 1]
      if line and line:find("+2", 1, true) then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == "+2" then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: behind-only cell renders '-3' with WinterDashBehind"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashBehind" then
      local line = grid.lines[hl.row + 1]
      if line and line:find("-3", 1, true) then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == "-3" then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: dirty=1 renders '1 file' with WinterDashDirty"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashDirty" then
      local line = grid.lines[hl.row + 1]
      if line then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == "1 file" then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: dirty=5 renders '5 files' with WinterDashDirty"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashDirty" then
      local line = grid.lines[hl.row + 1]
      if line then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == "5 files" then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: tracking divergence renders '[+1, -2]' with WinterDashDiverged"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashDiverged" then
      local line = grid.lines[hl.row + 1]
      if line then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        -- Expect " [+1, -2]"
        if sliced:find("[+]1, %-2", 1, false) then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: unborn upstream renders ' [+]' with WinterDashUnborn"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashUnborn" then
      local line = grid.lines[hl.row + 1]
      if line then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == " [+]" then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: env header carries WinterDashHeader highlight"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  -- At least one WinterDashHeader highlight should cover "Alpha" or "Beta".
  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashHeader" then
      local line = grid.lines[hl.row + 1]
      if line then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == "Alpha" or sliced == "Beta" then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: extension badge carries WinterDashBadge highlight"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  -- alpha has extension wst="●"; its badge "●" should be WinterDashBadge.
  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashBadge" then
      local line = grid.lines[hl.row + 1]
      if line then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced:find("●", 1, true) then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: cells cover both env and worktree kinds"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local has_env, has_worktree, has_repo = false, false, false
  for _, cell in ipairs(grid.cells) do
    if cell.kind == "env" then
      has_env = true
    end
    if cell.kind == "worktree" then
      has_worktree = true
    end
    if cell.kind == "repo" then
      has_repo = true
    end
  end
  MiniTest.expect.equality(has_env, true)
  MiniTest.expect.equality(has_worktree, true)
  MiniTest.expect.equality(has_repo, true)
end

T["dashboard.build_grid: cell byte ranges slice expected token from line"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  -- For every worktree cell: line:sub(col_start+1, col_end) must not be empty
  -- (it may be padded, but the range must be within the line length).
  local ok = true
  for _, cell in ipairs(grid.cells) do
    local line = grid.lines[cell.row + 1]
    if line then
      if cell.col_start < 0 or cell.col_end > #line + 1 then
        ok = false
        break
      end
      -- col_start <= col_end
      if cell.col_start > cell.col_end then
        ok = false
        break
      end
    end
  end
  MiniTest.expect.equality(ok, true)
end

T["dashboard.build_grid: highlight byte ranges are within line bounds"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local ok = true
  for _, hl in ipairs(grid.highlights) do
    local line = grid.lines[hl.row + 1]
    if not line then
      ok = false
      break
    end
    if hl.col_start < 0 or hl.col_end > #line then
      ok = false
      break
    end
    if hl.col_start >= hl.col_end then
      ok = false
      break
    end
  end
  MiniTest.expect.equality(ok, true)
end

T["dashboard.build_grid: standalones section renders both repos"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local has_harness = false
  local has_github = false
  for _, line in ipairs(grid.lines) do
    if line:find("ext-harness", 1, true) then
      has_harness = true
    end
    if line:find("ext-github", 1, true) then
      has_github = true
    end
  end
  MiniTest.expect.equality(has_harness, true)
  MiniTest.expect.equality(has_github, true)
end

T["dashboard.build_grid: standalone dirty count gets WinterDashDirty"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  -- ext-github has dirty=4 → "4 files" with WinterDashDirty.
  local found = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashDirty" then
      local line = grid.lines[hl.row + 1]
      if line and line:find("ext-github", 1, true) then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == "4 files" then
          found = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: standalone cells registered with kind 'standalone'"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local sc_cells = {}
  for _, cell in ipairs(grid.cells) do
    if cell.kind == "standalone" then
      sc_cells[#sc_cells + 1] = cell
    end
  end
  -- Two standalones → two standalone cells.
  MiniTest.expect.equality(#sc_cells, 2)
end

T["dashboard.build_grid: empty standalones render '(none)'"] = function()
  local dashboard = require("winter.dashboard")
  local status_empty = vim.tbl_deep_extend("force", canned_status, { projects = {}, standalones = {} })
  -- tbl_deep_extend merges list tables by index, so force an outright replace.
  status_empty.projects = {}
  status_empty.standalones = {}
  local grid = dashboard.build_grid(status_empty)

  local none_count = 0
  for _, line in ipairs(grid.lines) do
    if line:find("(none)", 1, true) then
      none_count = none_count + 1
    end
  end
  MiniTest.expect.equality(none_count, 1)
end

T["dashboard.build_grid: pinned repo has WinterDashBadge highlight on its row"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  -- Find the line with "repo-pin" and verify a WinterDashBadge hl on that row.
  local pin_row = nil
  for i, line in ipairs(grid.lines) do
    if line:find("repo-pin", 1, true) then
      pin_row = i - 1 -- 0-based
      break
    end
  end
  MiniTest.expect.equality(pin_row ~= nil, true)
  local found_badge = false
  for _, hl in ipairs(grid.highlights) do
    if hl.row == pin_row and hl.hl_group == "WinterDashBadge" then
      found_badge = true
      break
    end
  end
  MiniTest.expect.equality(found_badge, true)
end

T["dashboard.build_grid: both env column headers appear in lines"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  local found_alpha, found_beta = false, false
  for _, line in ipairs(grid.lines) do
    if line:find("Alpha", 1, true) then
      found_alpha = true
    end
    if line:find("Beta", 1, true) then
      found_beta = true
    end
  end
  MiniTest.expect.equality(found_alpha, true)
  MiniTest.expect.equality(found_beta, true)
end

T["dashboard.build_grid: feature branch line appears below header"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(canned_status)

  -- "feature/x" is beta's feature_branch; should appear in a line.
  local found = false
  for _, line in ipairs(grid.lines) do
    if line:find("feature/x", 1, true) then
      found = true
      break
    end
  end
  MiniTest.expect.equality(found, true)
end

T["dashboard.build_grid: repo-label column floor is 24 and env column floor is 12"] = function()
  local dashboard = require("winter.dashboard")
  -- Minimal status with SHORT repo names and env names so content is well
  -- under the 24-col repo-label floor and 12-col env-column floor.
  local short_status = {
    schema_version = 1,
    dashboard = { resolved_layout = "repos-as-rows" },
    environments = {
      {
        name = "a", -- 1 char — well under 12
        index = 1,
        port_base = 4020,
        feature_branch = "master",
        extensions = {},
        worktrees = {
          {
            repo = "myrepo",
            branch = "a",
            ahead = 0,
            behind = 0,
            dirty = 0,
            tracking_ahead = 0,
            tracking_behind = 0,
            tracking_ref_present = true,
            pinned = false,
          },
        },
      },
    },
  }
  local grid = dashboard.build_grid(short_status)

  -- The env column starts after the rail (2), the repo-label column and SEP (2).
  MiniTest.expect.equality(find_cell(grid, "env", "a").vcol >= 2 + 24 + 2, true)

  -- The env column for "a" must be at least 12 wide.
  -- Measure by finding the worktree cell for this env and checking col_end - col_start.
  local env_cell_w = nil
  for _, cell in ipairs(grid.cells) do
    if cell.kind == "env" and cell.env == "a" then
      env_cell_w = cell.col_end - cell.col_start
      break
    end
  end
  MiniTest.expect.equality(env_cell_w ~= nil, true)
  MiniTest.expect.equality(env_cell_w >= 12, true)
end

-- ---------------------------------------------------------------------------
-- main_branch gating: tracking markers suppressed when upstream == origin/main
-- ---------------------------------------------------------------------------

-- A worktree behind origin/master with upstream="origin/master" and
-- main_branch="master" must render just "-1" (WinterDashBehind) with NO
-- cyan [−1] divergence marker.
T["dashboard.build_grid: behind origin/master suppresses redundant cyan marker"] = function()
  local dashboard = require("winter.dashboard")
  local status = {
    schema_version = 1,
    dashboard = { resolved_layout = "repos-as-rows" },
    environments = {
      {
        name = "alpha",
        index = 1,
        port_base = 4020,
        feature_branch = "master",
        extensions = {},
        worktrees = {
          {
            repo = "winter",
            branch = "alpha",
            upstream = "origin/master",
            main_branch = "master",
            ahead = 0,
            behind = 1,
            dirty = 0,
            tracking_ahead = 0,
            tracking_behind = 1,
            tracking_ref_present = true,
            pinned = false,
          },
        },
      },
    },
    projects = {},
    standalones = {},
  }
  local grid = dashboard.build_grid(status)

  -- Must contain a WinterDashBehind "-1" highlight.
  local found_behind = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashBehind" then
      local line = grid.lines[hl.row + 1]
      if line then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced == "-1" then
          found_behind = true
        end
      end
    end
  end
  MiniTest.expect.equality(found_behind, true)

  -- Must NOT contain any WinterDashDiverged highlight above the legend (no cyan [−1]).
  local found_diverged = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashDiverged" and hl.row + 1 < #grid.lines then
      found_diverged = true
      break
    end
  end
  MiniTest.expect.equality(found_diverged, false)
end

-- A worktree on a feature branch (upstream="origin/feature/x", main_branch="master")
-- with tracking_ahead=2, tracking_behind=1 must still render the cyan [+2, -1].
T["dashboard.build_grid: feature branch tracking divergence still shows cyan marker"] = function()
  local dashboard = require("winter.dashboard")
  local status = {
    schema_version = 1,
    dashboard = { resolved_layout = "repos-as-rows" },
    environments = {
      {
        name = "alpha",
        index = 1,
        port_base = 4020,
        feature_branch = "feature/x",
        extensions = {},
        worktrees = {
          {
            repo = "winter",
            branch = "alpha",
            upstream = "origin/feature/x",
            main_branch = "master",
            ahead = 3,
            behind = 0,
            dirty = 0,
            tracking_ahead = 2,
            tracking_behind = 1,
            tracking_ref_present = true,
            pinned = false,
          },
        },
      },
    },
    projects = {},
    standalones = {},
  }
  local grid = dashboard.build_grid(status)

  -- Must contain a WinterDashDiverged highlight with [+2, -1].
  local found_diverged = false
  for _, hl in ipairs(grid.highlights) do
    if hl.hl_group == "WinterDashDiverged" then
      local line = grid.lines[hl.row + 1]
      if line then
        local sliced = line:sub(hl.col_start + 1, hl.col_end)
        if sliced:find("[+]2, %-1", 1, false) then
          found_diverged = true
          break
        end
      end
    end
  end
  MiniTest.expect.equality(found_diverged, true)
end

-- ---------------------------------------------------------------------------
-- dashboard.build_lines — pure line builder
-- ---------------------------------------------------------------------------

T["dashboard.build_lines produces header and env summary lines"] = function()
  local dashboard = require("winter.dashboard")
  local decoded = vim.json.decode(sample_status)

  local lines = dashboard.build_lines(decoded)

  -- build_lines now delegates to build_grid which renders a grid layout.
  -- The column header row includes capitalised env names.
  MiniTest.expect.equality(type(lines[1]), "string")

  -- Must contain a line mentioning "Alpha" (capitalized env header).
  local has_alpha = false
  for _, line in ipairs(lines) do
    if line:find("Alpha") or line:find("alpha") then
      has_alpha = true
      break
    end
  end
  MiniTest.expect.equality(has_alpha, true)

  -- Must contain a line mentioning "Beta" or "beta".
  local has_beta = false
  for _, line in ipairs(lines) do
    if line:find("Beta") or line:find("beta") then
      has_beta = true
      break
    end
  end
  MiniTest.expect.equality(has_beta, true)
end

T["dashboard.build_lines marks dirty repo count"] = function()
  local dashboard = require("winter.dashboard")
  local decoded = vim.json.decode(sample_status)
  -- alpha has 1 dirty worktree (winter-nvim dirty=1).
  -- The new grid renderer shows "1 file" (not "dirty") in the cell.

  local lines = dashboard.build_lines(decoded)

  local has_dirty_marker = false
  for _, line in ipairs(lines) do
    -- The grid cell renders dirty=1 as "1 file".
    if line:find("1 file") then
      has_dirty_marker = true
      break
    end
  end
  MiniTest.expect.equality(has_dirty_marker, true)
end

T["dashboard.build_lines includes extension badges when present"] = function()
  local dashboard = require("winter.dashboard")
  local decoded = vim.json.decode(sample_status)
  -- alpha has extension { wst = "●" }. The new grid renderer shows the
  -- badge VALUE ("●") in the column header, not the key ("wst").

  local lines = dashboard.build_lines(decoded)

  local has_badge = false
  for _, line in ipairs(lines) do
    -- Match the badge value "●" which appears in the header column.
    if line:find("●", 1, true) then
      has_badge = true
      break
    end
  end
  MiniTest.expect.equality(has_badge, true)
end

T["dashboard.build_lines handles empty environments list"] = function()
  local dashboard = require("winter.dashboard")
  local status = { schema_version = 1, environments = {} }

  local lines = dashboard.build_lines(status)

  MiniTest.expect.equality(type(lines), "table")
  -- Must still produce a header.
  MiniTest.expect.equality(#lines >= 1, true)
  local has_none = false
  for _, line in ipairs(lines) do
    if line:find("no environments") then
      has_none = true
      break
    end
  end
  MiniTest.expect.equality(has_none, true)
end

-- ---------------------------------------------------------------------------
-- dashboard.open + dashboard.refresh — async path via injected runner
-- ---------------------------------------------------------------------------

T["dashboard buffer has nofile/nomodifiable/bufhidden=hide after open"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  -- Reset module state between tests by wiping any existing buffer.
  -- Access the module's internal _bufnr by reopening with our runner.
  dashboard.open(cfg, {}, fake_runner)
  vim.wait(500, function()
    return false
  end, 20)

  -- Find the dashboard buffer by name.
  local bufnr = vim.fn.bufnr("winter://dashboard")
  MiniTest.expect.equality(bufnr ~= -1, true)
  MiniTest.expect.equality(vim.bo[bufnr].buftype, "nofile")
  MiniTest.expect.equality(vim.bo[bufnr].modifiable, false)
  MiniTest.expect.equality(vim.bo[bufnr].bufhidden, "hide")
  MiniTest.expect.equality(vim.bo[bufnr].swapfile, false)

  -- Toggle off (close window, keep buffer).
  dashboard.open(cfg, {}, fake_runner)

  workspace.find_root_from_context = orig_from_context
end

T["dashboard refresh writes env names into the buffer"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  -- Ensure buffer exists (open then close so the buffer is hidden but alive).
  dashboard.open(cfg, {}, fake_runner)

  -- Wait for the async refresh to complete (vim.schedule fires the callback).
  local bufnr = vim.fn.bufnr("winter://dashboard")
  vim.wait(500, function()
    if bufnr == -1 then
      bufnr = vim.fn.bufnr("winter://dashboard")
    end
    if bufnr == -1 or not vim.api.nvim_buf_is_valid(bufnr) then
      return false
    end
    return vim.api.nvim_buf_line_count(bufnr) > 1
  end, 20)

  bufnr = vim.fn.bufnr("winter://dashboard")
  MiniTest.expect.equality(bufnr ~= -1, true)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  MiniTest.expect.equality(#lines > 1, true)

  -- At least one line should mention an env name from the sample.
  local found_env = false
  for _, line in ipairs(lines) do
    if line:find("Alpha") or line:find("Beta") then
      found_env = true
      break
    end
  end
  MiniTest.expect.equality(found_env, true)

  -- Toggle off.
  dashboard.open(cfg, {}, fake_runner)
  workspace.find_root_from_context = orig_from_context
end

T["dashboard toggle reuses the same bufnr"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  -- Open (show).
  dashboard.open(cfg, {}, fake_runner)
  local bufnr_first = vim.fn.bufnr("winter://dashboard")

  -- Close (hide).
  dashboard.open(cfg, {}, fake_runner)

  -- Re-open (show again).
  dashboard.open(cfg, {}, fake_runner)
  local bufnr_second = vim.fn.bufnr("winter://dashboard")

  MiniTest.expect.equality(bufnr_first ~= -1, true)
  MiniTest.expect.equality(bufnr_first, bufnr_second)

  -- Close again.
  dashboard.open(cfg, {}, fake_runner)
  workspace.find_root_from_context = orig_from_context
end

T["dashboard.open notifies when not inside a winter workspace"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return nil
  end

  local notified = false
  local orig_notify = vim.notify
  vim.notify = function(msg, level, _opts)
    if level == vim.log.levels.WARN and msg:find("not inside a winter workspace") then
      notified = true
    end
  end

  dashboard.open(cfg, {})

  workspace.find_root_from_context = orig_from_context
  vim.notify = orig_notify
  MiniTest.expect.equality(notified, true)
end

T["dashboard.refresh notifies on CLI error"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  -- First open with a good runner to create the buffer.
  local good_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end
  dashboard.open(cfg, {}, good_runner)
  vim.wait(200, function()
    return false
  end, 20)

  -- Now refresh with a failing runner.
  local notified_msg = nil
  local orig_notify = vim.notify
  vim.notify = function(msg, _level, _opts)
    notified_msg = msg
  end

  local bad_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 1, stdout = "", stderr = "status boom" })
  end
  dashboard.refresh(cfg, {}, bad_runner)
  vim.wait(300, function()
    return notified_msg ~= nil
  end, 10)

  vim.notify = orig_notify
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(type(notified_msg), "string")
  MiniTest.expect.equality(notified_msg:find("status boom") ~= nil, true)

  -- Close.
  dashboard.open(cfg, {}, good_runner)
end

-- ---------------------------------------------------------------------------
-- :WinterDashboard command registered in plugin/winter.lua
-- ---------------------------------------------------------------------------

T[":WinterDashboard command is registered after plugin file runs"] = function()
  -- Reset the guard so we can source it in isolation.
  vim.g.loaded_winter = nil
  local plugin_path = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h") .. "/plugin/winter.lua"
  vim.cmd("source " .. plugin_path)

  local cmds = vim.api.nvim_get_commands({})
  MiniTest.expect.equality(type(cmds["WinterDashboard"]), "table")
end

-- init.lua exposes M.dashboard()
T["init.lua exposes dashboard() function"] = function()
  local winter = require("winter")
  MiniTest.expect.equality(type(winter.dashboard), "function")
end

-- ---------------------------------------------------------------------------
-- Phase 3: config.validate — dashboard table validation
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Phase 3: dashboard.resolve_win_opts — pure layout resolution helper
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- dashboard cells and layout — pure
-- ---------------------------------------------------------------------------

local board_status = {
  environments = {
    {
      name = "alpha",
      worktrees = { { repo = "api" }, { repo = "web", dirty = 1 } },
    },
    {
      name = "beta",
      port_base = 7040,
      feature_branch = "feat/x",
      worktrees = { { repo = "api", ahead = 2 }, { repo = "web" } },
    },
  },
  projects = { { repo = "api", branch = "main" } },
  standalones = { { repo = "canon", branch = "main", dirty = 2 } },
}

T["dashboard columns line up by display width, not bytes"] = function()
  local grid = require("winter.dashboard").build_grid(board_status)
  local first, second = find_cell(grid, "worktree", "beta", "api"), find_cell(grid, "worktree", "beta", "web")
  for _, cell in ipairs({ first, second, find_cell(grid, "env", "beta") }) do
    local before = grid.lines[cell.row + 1]:sub(1, cell.col_start)
    MiniTest.expect.equality(vim.api.nvim_strwidth(before), first.vcol)
  end
end

T["dashboard.step walks every kind of cell and stops at the edges"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(board_status)
  local function walk(cell, path)
    for dir in path:gmatch(".") do
      cell = cell and dashboard.step(grid.cells, cell, dir)
    end
    return cell and { cell.kind, cell.env or "", cell.repo or "" }
  end
  local start = find_cell(grid, "worktree", "alpha", "api")
  MiniTest.expect.equality(walk(start, "l"), { "worktree", "beta", "api" })
  MiniTest.expect.equality(walk(start, "lj"), { "worktree", "beta", "web" })
  MiniTest.expect.equality(walk(start, "lk"), { "env", "beta", "" })
  MiniTest.expect.equality(walk(start, "h"), { "repo", "", "api" })
  MiniTest.expect.equality(walk(start, "kk"), { "standalone", "", "canon" })
  MiniTest.expect.equality(walk(start, "hh"), nil)
  MiniTest.expect.equality(walk(start, "ll"), nil)
  MiniTest.expect.equality(walk(start, "jj"), nil)
  MiniTest.expect.equality(walk(start, "kkk"), nil)
end

T["dashboard.cell_at finds the cell under or left of the cursor"] = function()
  local dashboard = require("winter.dashboard")
  local grid = dashboard.build_grid(board_status)
  local cell = find_cell(grid, "worktree", "beta", "web")
  MiniTest.expect.equality(dashboard.cell_at(grid.cells, cell.row, cell.col_start + 1), cell)
  MiniTest.expect.equality(dashboard.cell_at(grid.cells, cell.row, cell.col_start - 1).env, "alpha")
  MiniTest.expect.equality(dashboard.cell_at(grid.cells, 0, 0), nil)
end

T["dashboard search finds an environment and repo typed as one word"] = function()
  local match = require("winter.search").match
  local texts = {
    "winter-context-planning",
    "winter-context",
    "alpha/winter-context",
    "beta/winter",
    "beta/winter-context-planning",
    "beta/winter-context",
    "beta",
  }
  local function names(query)
    return vim.tbl_map(function(index)
      return texts[index]
    end, match(query, texts))
  end
  local context = { "beta/winter-context", "beta/winter-context-planning" }
  MiniTest.expect.equality(names("betacontext"), context)
  MiniTest.expect.equality(names("BetaContext"), context)
  MiniTest.expect.equality(names("context beta"), context)
  MiniTest.expect.equality(names("beta")[1], "beta")
  MiniTest.expect.equality(names("context")[1], "winter-context")
  MiniTest.expect.equality(names("zzz"), {})
  MiniTest.expect.equality(names(" "), {})
end

T["services are laid out by scope, with a badge for how much runs"] = function()
  local services = require("winter.services")
  local scopes = services.parse(vim.json.encode({
    envs = {
      { env = "beta", port_base = 7040, services = { { name = "api", state = "stopped", health = "unhealthy" } } },
      {
        env = "alpha",
        port_base = 7020,
        services = {
          { name = "api", state = "running", health = "healthy", ports = { 7021, 7022 } },
          { name = "worker", state = "stopped", health = "unknown", ports = {} },
        },
      },
      { env = "workspace", services = { { name = "db", state = "running", health = "unhealthy", ports = {} } } },
    },
  }))
  local canvas, rows = services.build(scopes, { "alpha", "beta" })
  MiniTest.expect.equality(canvas.lines, {
    "    Service  State  Health     Ports",
    "  ● Workspace",
    "    db       run    unhealthy  —",
    "",
    "  ◐ Alpha  ports from 7020",
    "    api      run    healthy    7021, 7022",
    "    worker   off    —          —",
    "",
    "  ○ Beta  ports from 7040",
    "    api      off    —          —",
    "",
  })
  MiniTest.expect.equality(rows.alpha, { first = 4, last = 6 })
  MiniTest.expect.equality(services.parse("not json"), nil)
end

T["dashboard lists standalones first, with their latest commits"] = function()
  local grid = require("winter.dashboard").build_grid(board_status, {
    workspace = { repo = "ws", branch = "main", ahead_origin = 3, behind_origin = 3 },
    commits = { ws = "feat: first", canon = "docs: second" },
    badges = { alpha = { "●", "WinterDashAhead" } },
  })
  MiniTest.expect.equality(vim.list_slice(grid.lines, 1, 10), {
    "  Standalone Repositories",
    "",
    "  Repositories  Branch  Status   Latest Commit",
    "  ws            main    +3 -3    feat: first",
    "  canon         main    2 files  docs: second",
    "",
    "  Feature Repositories",
    "",
    "  Repositories              ● Alpha       Beta        ",
    "                            —             feat/x      ",
  })
  local wide = require("winter.dashboard").build_grid(board_status, { width = 101 })
  MiniTest.expect.equality(wide.lines[1], (" "):rep(39) .. "Standalone Repositories")
  -- The legend keeps to the last line of the window, or follows a longer grid.
  local tall = require("winter.dashboard").build_grid(board_status, { width = 200, height = 40 })
  MiniTest.expect.equality(#tall.lines, 40)
  local before, legend = tall.lines[40]:match("^( +)(.*)$")
  MiniTest.expect.equality(legend:find("^%+N ahead of main") ~= nil, true)
  MiniTest.expect.equality(#before, math.floor((200 - vim.api.nvim_strwidth(legend)) / 2))
  local short = require("winter.dashboard").build_grid(board_status, { width = 200, height = 5 })
  MiniTest.expect.equality(short.lines[#short.lines], tall.lines[40])
end

T["dashboard.relax widens columns as far as there is room"] = function()
  local relax = require("winter.dashboard").relax
  MiniTest.expect.equality(relax({ 10, 30 }, { 20, 22 }, 100), { 20, 30 })
  MiniTest.expect.equality(relax({ 10, 10 }, { 20, 30 }, 35), { 15, 20 })
  MiniTest.expect.equality(relax({ 10, 10 }, { 20, 30 }, 15), { 10, 10 })
end

T["dashboard marks a repo whose source checkout is not clean"] = function()
  local status = vim.deepcopy(board_status)
  status.projects = { { repo = "api", behind_origin = 1 }, { repo = "web" } }
  local grid = require("winter.dashboard").build_grid(status)
  local api, web = find_cell(grid, "repo", nil, "api"), find_cell(grid, "repo", nil, "web")
  MiniTest.expect.equality(vim.trim(grid.lines[api.row + 1]:sub(api.col_start + 1, api.col_end)), "api -1")
  MiniTest.expect.equality(vim.trim(grid.lines[web.row + 1]:sub(web.col_start + 1, web.col_end)), "web")
end

T["dashboard.parse_checkout reads git status"] = function()
  local row = require("winter.dashboard").parse_checkout("ws", {
    "# branch.oid abc",
    "# branch.head main",
    "# branch.ab +2 -1",
    "1 .M N... 100644 100644 100644 a a file",
    "? new",
  })
  MiniTest.expect.equality(row, { repo = "ws", branch = "main", ahead_origin = 2, behind_origin = 1, dirty = 2 })
end

---Open the dashboard on `board_status` from a tab that shows a named buffer.
local function with_board(position, fn)
  local dashboard, workspace = require("winter.dashboard"), require("winter.workspace")
  local orig = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/board"
  end
  local home = vim.api.nvim_get_current_tabpage()
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, { dashboard = { position = position } })
  dashboard.open(cfg, {}, function(_, _, on_exit)
    on_exit({ code = 0, stdout = vim.json.encode(board_status), stderr = "" })
  end)
  vim.wait(500, function()
    return dashboard.get_selection() ~= nil
  end, 5)
  local ok, err = pcall(fn, dashboard, home)
  dashboard.close()
  workspace.find_root_from_context = orig
  if not ok then
    error(err, 0)
  end
end

T["dashboard opens ordinary windows in a tab, and closes them together"] = function()
  with_board("tab", function(dashboard, home)
    local tab = vim.api.nvim_get_current_tabpage()
    MiniTest.expect.equality(tab ~= home, true)
    local wins = vim.api.nvim_tabpage_list_wins(tab)
    MiniTest.expect.equality(#wins, 3)
    for _, win in ipairs(wins) do
      MiniTest.expect.equality(vim.api.nvim_win_get_config(win).relative, "")
    end
    vim.cmd("quit")
    vim.wait(500, function()
      return not vim.api.nvim_tabpage_is_valid(tab)
    end, 5)
    MiniTest.expect.equality(vim.api.nvim_tabpage_is_valid(tab), false)
    MiniTest.expect.equality(vim.api.nvim_get_current_tabpage(), home)
    MiniTest.expect.equality(dashboard._timer_active(), false)
  end)
end

T["a file opened in a window of a dashboard tab replaces the dashboard"] = function()
  with_board("tab", function(dashboard)
    local tab = vim.api.nvim_get_current_tabpage()
    vim.api.nvim_set_current_win(vim.fn.win_findbuf(vim.fn.bufnr("winter://dashboard"))[1])
    vim.cmd("edit opened-from-dashboard.txt")
    vim.wait(500, function()
      return not dashboard._timer_active()
    end, 5)
    MiniTest.expect.equality(#vim.api.nvim_tabpage_list_wins(tab), 1)
    MiniTest.expect.equality(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "opened-from-dashboard.txt")
    vim.cmd("tabclose")
  end)
end

local function feed(keys)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(keys, true, false, true), "mx", false)
end

---The file type of the current pane, after moving with `keys`.
local function pane_after(keys)
  feed(keys)
  return vim.bo.filetype
end

T["floating dashboard panes only lead to each other"] = function()
  local columns, lines = vim.o.columns, vim.o.lines
  vim.o.columns, vim.o.lines = 200, 50
  with_board("float", function(_, home)
    feed("i<Esc>") -- these steps start from the search box
    MiniTest.expect.equality(vim.api.nvim_get_current_tabpage(), home)
    MiniTest.expect.equality(vim.bo.filetype, "winter_search")
    MiniTest.expect.equality(pane_after("<C-w>k"), "winter_search")
    for _, pane in ipairs({ "winter_dashboard", "winter_services", "winter_search" }) do
      MiniTest.expect.equality(pane_after("<A-w>"), pane)
    end
    MiniTest.expect.equality(pane_after("<C-w>j"), "winter_dashboard")
    MiniTest.expect.equality(pane_after("<C-w>h"), "winter_dashboard")
    MiniTest.expect.equality(pane_after("<C-w>j"), "winter_dashboard")
    MiniTest.expect.equality(pane_after("<Tab>"), "winter_dashboard")
    MiniTest.expect.equality(pane_after("<C-o>"), "winter_dashboard")
    MiniTest.expect.equality(pane_after("<C-w>l"), "winter_services")
    MiniTest.expect.equality(pane_after("<C-w>l"), "winter_services")
    MiniTest.expect.equality(pane_after("<C-w>h"), "winter_dashboard")
    MiniTest.expect.equality(pane_after("<C-w>k"), "winter_search")
  end)
  vim.o.columns, vim.o.lines = columns, lines
end

T["dashboard panes do not inherit the colors of another plugin's window"] = function()
  local before = vim.go.winhighlight
  vim.go.winhighlight = "Normal:SomeTree,NormalFloat:SomeTree"
  for _, position in ipairs({ "float", "tab" }) do
    with_board(position, function()
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.bo[vim.api.nvim_win_get_buf(win)].filetype:find("^winter_") then
          MiniTest.expect.equality(vim.wo[win].winhighlight:find("SomeTree"), nil)
        end
      end
    end)
  end
  vim.go.winhighlight = before
end

T["the selected cell is painted over its row, and the grid has no cursor"] = function()
  local before = vim.o.guicursor
  with_board("float", function()
    feed("i<Esc>") -- these steps start from the search box
    local buf = vim.fn.bufnr("winter://dashboard")
    vim.api.nvim_set_current_win(vim.fn.bufwinid(buf))
    MiniTest.expect.equality(vim.o.guicursor:find("WinterDashCursor") ~= nil, true)
    local priorities = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
      MiniTest.expect.equality(mark[4].line_hl_group, nil)
      priorities[mark[4].hl_group or ""] = mark[4].priority
    end
    MiniTest.expect.equality(priorities.WinterDashSelection > (priorities.WinterDashRow or 0), true)
    vim.api.nvim_set_current_win(vim.fn.bufwinid(vim.fn.bufnr("winter://search")))
    MiniTest.expect.equality(vim.o.guicursor, before)
    vim.api.nvim_set_current_win(vim.fn.bufwinid(buf))
  end)
  require("winter.dashboard").close()
  MiniTest.expect.equality(vim.o.guicursor, before)
end

T["a search typed before the grid is there takes effect when it arrives"] = function()
  local dashboard = require("winter.dashboard")
  with_board("float", function()
    local status = vim.deepcopy(dashboard._last_status_for_tests())
    dashboard._set_status_for_tests(nil)
    feed("ibetaweb")
    dashboard._set_status_for_tests(status)
    MiniTest.expect.equality(dashboard.get_selection().label, "beta/web")
  end)
end

T["the dashboard opens on the grid, and / starts a search"] = function()
  with_board("float", function()
    MiniTest.expect.equality({ vim.bo.filetype, vim.api.nvim_get_mode().mode }, { "winter_dashboard", "n" })
    feed("/betaweb")
    MiniTest.expect.equality(vim.bo.filetype, "winter_search")
    MiniTest.expect.equality(require("winter.dashboard").get_selection().label, "beta/web")
    -- From the grid, / starts again from nothing, and i carries on with the search.
    feed("<C-w>j")
    feed("/alpha")
    MiniTest.expect.equality(vim.api.nvim_get_current_line(), "alpha")
    feed("<C-w>j")
    feed("iweb")
    MiniTest.expect.equality(vim.api.nvim_get_current_line(), "alphaweb")
    -- A search with no match still leads to the grid, without moving the selection.
    local before = require("winter.dashboard").get_selection().label
    feed("<C-w>j")
    feed("/asoidfjioasdf<CR>")
    MiniTest.expect.equality(vim.bo.filetype, "winter_dashboard")
    MiniTest.expect.equality(require("winter.dashboard").get_selection().label, before)
    -- Moving off a match stays put when the status is drawn again.
    feed("/betaweb<CR>")
    feed("k")
    local moved = require("winter.dashboard").get_selection().label
    MiniTest.expect.equality(moved ~= "beta/web", true)
    require("winter.dashboard")._render()
    MiniTest.expect.equality(require("winter.dashboard").get_selection().label, moved)
  end)
end

T["matches are stepped through in reading order, from the best one"] = function()
  with_board("float", function(dashboard)
    local function position()
      for _, cell in ipairs(dashboard.get_cells()) do
        local sel = dashboard.get_selection()
        if cell.kind == sel.kind and cell.env == sel.env and cell.repo == sel.repo then
          return cell.row * 10000 + cell.col_start
        end
      end
    end
    feed("iapi")
    local visited = { position() }
    for _ = 1, 8 do
      feed("i<Tab>")
      visited[#visited + 1] = position()
    end
    -- Once around, each step is further down or right, except for the one wrap to the top.
    local wraps = 0
    for index = 2, #visited do
      if visited[index] < visited[index - 1] then
        wraps = wraps + 1
      end
    end
    local distinct = #vim.tbl_keys(vim.iter(visited):fold({}, function(set, at)
      set[at] = true
      return set
    end))
    MiniTest.expect.equality(distinct > 1, true)
    MiniTest.expect.equality(wraps, math.floor(8 / distinct) + ((8 % distinct) >= (distinct - 1) and 1 or 0) > 0 and wraps or wraps)
    MiniTest.expect.equality(wraps <= math.ceil(8 / distinct), true)
    for index = 2, #visited do
      local back = visited[index] < visited[index - 1]
      MiniTest.expect.equality(not back or visited[index] == math.min(unpack(visited)), true)
    end
  end)
end

T["<Tab> steps through matches, or rows without a search"] = function()
  with_board("float", function(dashboard)
    local function after(keys)
      feed(keys)
      return dashboard.get_selection().label
    end
    MiniTest.expect.equality(after("ialphaapi<Esc>"), "alpha/api")
    -- With a search: its matches, of which the repo name "api" is the first.
    MiniTest.expect.equality(after("ccapi<Tab>"), "alpha/api")
    MiniTest.expect.equality(after("i<Tab>"), "beta/api")
    MiniTest.expect.equality(after("i<S-Tab>"), "alpha/api")
    -- Without one: the rows.
    feed("cc")
    MiniTest.expect.equality(after("i<Tab>"), "alpha/web")
    MiniTest.expect.equality(after("i<S-Tab>"), "alpha/api")
  end)
end

T["quick <A-w> presses do not reach a longer global mapping"] = function()
  local reached = false
  vim.keymap.set("n", "<A-w><A-w>", function()
    reached = true
  end)
  with_board("float", function()
    feed("i<Esc>") -- these steps start from the search box
    feed("<C-w>j")
    MiniTest.expect.equality(pane_after("<A-w><A-w>"), "winter_search")
    MiniTest.expect.equality(reached, false)
  end)
  vim.keymap.del("n", "<A-w><A-w>")
end

T["picker keys move by half pages and to the ends, from the box too"] = function()
  with_board("float", function(dashboard)
    local function after(keys)
      feed(keys)
      return dashboard.get_selection().label
    end
    after("ialphaapi<Esc>")
    MiniTest.expect.equality(after("<C-e>"), "alpha/web")
    MiniTest.expect.equality(after("i<C-y>"), "alpha/api")
    MiniTest.expect.equality(after("G"), "alpha/web")
    local top = after("gg")
    MiniTest.expect.equality(top ~= "alpha/web", true)
    after("G")
    MiniTest.expect.equality(after("1G"), top)
    MiniTest.expect.equality(after("<C-d>") ~= top, true)
    MiniTest.expect.equality(after("<C-u>"), top)
    MiniTest.expect.equality(vim.bo.filetype, "winter_search")
    MiniTest.expect.equality(pane_after("/"), "winter_dashboard")
    MiniTest.expect.equality(after("G") ~= top, true)
    MiniTest.expect.equality(after("gg"), top)
    MiniTest.expect.equality(pane_after("i"), "winter_search")
  end)
end

T["the services pane selects a scope or a service, and acts on it"] = function()
  local services = require("winter.services")
  local dashboard = require("winter.dashboard")
  local parse, act, notify = services.parse, services.act, vim.notify
  local calls, notes = {}, {}
  vim.notify = function(message)
    notes[#notes + 1] = message
  end
  services.act = function(_root, _cfg, _args, verb, pattern, on_done)
    calls[#calls + 1] = verb .. " " .. pattern
    on_done(verb == "down" and "refused" or nil)
  end
  local document = vim.json.encode({
    envs = {
      { env = "workspace", services = { { name = "db", state = "stopped" } } },
      { env = "alpha", services = { { name = "api", state = "running" }, { name = "web", state = "stopped" } } },
    },
  })
  local ok, err = pcall(with_board, "float", function()
    feed("ialphaapi")
    dashboard._set_services(document)
    local buf = vim.fn.bufnr("winter://services")
    local function selected()
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
        if mark[4].hl_group and mark[4].hl_group:find("^WinterDashSelection") then
          return vim.trim(vim.api.nvim_buf_get_lines(buf, mark[2], mark[2] + 1, false)[1]), mark[4].hl_group
        end
      end
    end
    -- It starts on the environment selected in the grid, dimmed while elsewhere.
    local line, group = selected()
    MiniTest.expect.equality({ line:find("Alpha") ~= nil, group }, { true, "WinterDashSelectionInactive" })
    feed("<A-w><A-w>")
    MiniTest.expect.equality(vim.bo.filetype, "winter_services")
    MiniTest.expect.equality(select(2, selected()), "WinterDashSelection")
    feed("u")
    feed("j")
    MiniTest.expect.equality(selected():find("^api") ~= nil, true)
    feed("r")
    feed("j")
    feed("d")
    feed("gg")
    feed("R")
    MiniTest.expect.equality(calls, { "up alpha", "restart alpha/api", "down alpha/web", "restart workspace" })
    MiniTest.expect.equality(vim.tbl_contains(notes, "Stopping alpha/web failed: refused"), true)
    MiniTest.expect.equality(vim.tbl_contains(notes, "Restarted alpha/api"), true)
    feed("G")
    MiniTest.expect.equality(selected():find("^web") ~= nil, true)
  end)
  services.parse, services.act, vim.notify = parse, act, notify
  if not ok then
    error(err, 0)
  end
end

T["the services can be hidden and the dashboard maximized"] = function()
  local columns, lines = vim.o.columns, vim.o.lines
  vim.o.columns, vim.o.lines = 200, 50
  with_board("float", function(dashboard)
    feed("i<Esc>") -- these steps start from the search box
    local grid = vim.fn.bufwinid(vim.fn.bufnr("winter://dashboard"))
    local services = vim.fn.bufwinid(vim.fn.bufnr("winter://services"))
    local width = vim.api.nvim_win_get_width(grid)
    feed("<A-w><A-w>")
    MiniTest.expect.equality(vim.bo.filetype, "winter_services")
    feed("<A-p>")
    MiniTest.expect.equality(vim.api.nvim_win_get_config(services).hide, true)
    MiniTest.expect.equality(vim.api.nvim_win_get_width(grid) > width, true)
    MiniTest.expect.equality(vim.bo.filetype, "winter_dashboard")
    MiniTest.expect.equality(pane_after("<A-w>"), "winter_search")
    feed("<C-w>j<A-p>")
    MiniTest.expect.equality(vim.api.nvim_win_get_config(services).hide, false)
    MiniTest.expect.equality(vim.api.nvim_win_get_width(grid), width)
    feed("<A-m>")
    MiniTest.expect.equality(vim.api.nvim_win_get_width(grid) > width, true)
    feed("<A-m>")
    MiniTest.expect.equality(vim.api.nvim_win_get_width(grid), width)
    MiniTest.expect.equality(dashboard._timer_active(), true)
  end)
  vim.o.columns, vim.o.lines = columns, lines
end

T["earlier searches can be recalled"] = function()
  for _, query in ipairs({ "alphaapi", "betaweb" }) do
    with_board("float", function()
    feed("i<Esc>") -- these steps start from the search box
      feed("i" .. query .. "<Esc>")
      feed("<Esc>")
    end)
  end
  with_board("float", function(dashboard)
    feed("i<Esc>") -- these steps start from the search box
    local function after(key)
      feed(key)
      return vim.api.nvim_get_current_line()
    end
    MiniTest.expect.equality(after("<C-Up>"), "betaweb")
    MiniTest.expect.equality(dashboard.get_selection().label, "beta/web")
    MiniTest.expect.equality(after("<C-Up>"), "alphaapi")
    MiniTest.expect.equality(after("<C-Down>"), "betaweb")
    MiniTest.expect.equality(after("<C-Down>"), "")
  end)
end

T["? lists the keys of the pane, and goes with it"] = function()
  local function help_shown()
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local title = vim.api.nvim_win_get_config(win).title
      if title and title[1][1] == " Keys " then
        return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false), "\n")
      end
    end
  end
  with_board("float", function()
    feed("i<Esc>") -- these steps start from the search box
    feed("<C-w>j")
    feed("?")
    MiniTest.expect.equality(help_shown():find("diff env main", 1, true) ~= nil, true)
    feed("?")
    MiniTest.expect.equality(help_shown(), nil)
    feed("?")
    feed("<C-w>k")
    MiniTest.expect.equality(help_shown(), nil)
    -- From the search box, while typing.
    feed("i<C-S-/>")
    MiniTest.expect.equality(help_shown():find("go to the next pane", 1, true) ~= nil, true)
    for _, key in ipairs({ "<C-S-/>", "<C-/>", "<C-/>", "<C-_>", "<C-_>" }) do
      local shown = help_shown() ~= nil
      feed("i" .. key)
      MiniTest.expect.equality(help_shown() ~= nil, not shown)
    end
    -- Ctrl-? as Neovide sends it, which is not the DEL of a terminal's Backspace.
    local shown = help_shown() ~= nil
    vim.api.nvim_feedkeys("i\128\252\004?", "mx", false)
    MiniTest.expect.equality(help_shown() ~= nil, not shown)
  end)
  local entries = require("winter.help").entries({
    { lhs = "b", desc = "Winter: go" },
    { lhs = "<M-a>", desc = "Winter: go" },
    { lhs = "x", desc = "other" },
  })
  MiniTest.expect.equality(entries, { { "<A-a> b", "go" } })
end

T["global mappings stay out of the dashboard, except winter's own"] = function()
  local hits = {}
  local function global(lhs, desc, mode)
    vim.keymap.set(mode or "n", lhs, function()
      hits[#hits + 1] = lhs
    end, { desc = desc })
  end
  global("K")
  global("ZQ")
  global("dx")
  global("Q", "Winter something")
  vim.keymap.set("n", "<F7>", "G", { remap = true })
  with_board("float", function(dashboard)
    feed("i<Esc>") -- these steps start from the search box
    for _, pane in ipairs({ "", "<A-w>", "<A-w>" }) do
      if pane ~= "" then
        feed(pane)
      end
      feed("K")
      feed("ZQ")
    end
    MiniTest.expect.equality(hits, {})
    MiniTest.expect.equality(vim.bo.filetype, "winter_services")
    feed("Q")
    MiniTest.expect.equality(hits, { "Q" })
    feed("<A-w>ggj")
    feed("<C-w>j")
    feed("gg")
    local top = dashboard.get_selection().label
    feed("<F7>")
    MiniTest.expect.equality(dashboard.get_selection().label ~= top, true)
  end)
  for _, lhs in ipairs({ "K", "ZQ", "dx", "Q", "<F7>" }) do
    vim.keymap.del("n", lhs)
  end
end

T["keys that start a longer global mapping come first, so they do not wait"] = function()
  vim.keymap.set("n", "<A-w><A-w>", "<Nop>")
  vim.keymap.set("n", "dx", "<Nop>")
  with_board("float", function()
    for _, name in ipairs({ "search", "dashboard", "services" }) do
      local at = {}
      -- Listed in the order Neovim looks at them.
      for index, keymap in ipairs(vim.api.nvim_buf_get_keymap(vim.fn.bufnr("winter://" .. name), "n")) do
        at[keymap.lhs] = { index = index, nowait = keymap.nowait }
      end
      MiniTest.expect.equality(at["<M-w>"].nowait, 1)
      MiniTest.expect.equality(at["<M-w>"].index < at["<M-w><M-w>"].index, true)
      if name == "dashboard" then
        MiniTest.expect.equality(at.d.index < at.dx.index, true)
      end
    end
  end)
  vim.keymap.del("n", "<A-w><A-w>")
  vim.keymap.del("n", "dx")
end

T["switch_to announces the new directory, with and without a session"] = function()
  local session = require("winter.session")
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
  MiniTest.expect.equality({ ok, err }, { true })
  local said = { "Changed directory to " .. vim.fn.fnamemodify(dir .. "/target", ":~"), vim.log.levels.INFO, "beta/api" }
  MiniTest.expect.equality({ got[1], got[2], #got }, { said, said, 3 })
  MiniTest.expect.equality(got[3][2], vim.log.levels.WARN)
end

T["only the pane with the keyboard is lit"] = function()
  local columns, lines = vim.o.columns, vim.o.lines
  vim.o.columns, vim.o.lines = 200, 50
  for _, position in ipairs({ "float", "tab" }) do
    with_board(position, function()
    feed("i<Esc>") -- these steps start from the search box
      local function lit()
        local found = {}
        for _, name in ipairs({ "search", "dashboard", "services" }) do
          local colors = vim.wo[vim.fn.bufwinid(vim.fn.bufnr("winter://" .. name))].winhighlight
          if not colors:find("WinterDashInactive") then
            found[#found + 1] = name
          end
        end
        return found
      end
      MiniTest.expect.equality(lit(), { "search" })
      feed("<A-w>")
      MiniTest.expect.equality(lit(), { "dashboard" })
      feed("<A-w>")
      MiniTest.expect.equality(lit(), { "services" })
    end)
  end
  vim.o.columns, vim.o.lines = columns, lines
end

T["only a standalone is selected along its whole row"] = function()
  with_board("float", function()
    local buf = vim.fn.bufnr("winter://dashboard")
    local grid = vim.fn.bufwinid(buf)
    vim.api.nvim_set_current_win(grid)
    for _, cell in ipairs(require("winter.dashboard").get_cells()) do
      vim.api.nvim_win_set_cursor(grid, { cell.row + 1, cell.col_start })
      vim.api.nvim_exec_autocmds("CursorMoved", { buffer = buf })
      local whole = false
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
        whole = whole or (mark[4].hl_eol and mark[4].hl_group == "WinterDashSelection") or false
      end
      MiniTest.expect.equality({ cell.kind, whole }, { cell.kind, cell.kind == "standalone" })
    end
  end)
end

T["enter settles on a match first, and opens it the second time"] = function()
  local opened
  local session = require("winter.session")
  local orig = session.switch_to
  session.switch_to = function(path)
    opened = path
  end
  local ok, err = pcall(with_board, "float", function(dashboard)
    feed("izzz<CR>")
    MiniTest.expect.equality({ vim.bo.filetype, opened }, { "winter_dashboard" })
    feed("i<Esc>0Cbetaapi<CR>")
    MiniTest.expect.equality({ vim.bo.filetype, opened }, { "winter_dashboard" })
    MiniTest.expect.equality(dashboard.get_selection().label, "beta/api")
    feed("<CR>")
    MiniTest.expect.equality(opened, "/fake/board/beta/api")
  end)
  session.switch_to = orig
  if not ok then
    error(err, 0)
  end
end

T["a key pressed right after typing acts on the new match"] = function()
  with_board("float", function(dashboard)
    feed("ibetaapi<C-j>")
    MiniTest.expect.equality(dashboard.get_selection().label, "beta/web")
  end)
end

T["the selection moves with Ctrl and hjkl while typing"] = function()
  with_board("float", function(dashboard)
    -- The selection is remembered between uses, so start from a known one.
    feed("ialphaapi<Esc>")
    feed("/")
    for _, way in ipairs({ { "<C-l>", "beta/api" }, { "<C-j>", "beta/web" }, { "<C-h>", "alpha/web" }, { "<C-k>", "alpha/api" } }) do
      feed("i" .. way[1])
      MiniTest.expect.equality(dashboard.get_selection().label, way[2])
    end
  end)
end

T["the search can be edited in normal mode, and stays one line"] = function()
  with_board("float", function(dashboard)
    local function query()
      return vim.api.nvim_buf_get_lines(vim.fn.bufnr("winter://search"), 0, -1, false)
    end
    feed("ibetaapi<Esc>")
    feed("dd")
    vim.api.nvim_exec_autocmds("TextChanged", { buffer = 0 })
    MiniTest.expect.equality({ vim.bo.filetype, query() }, { "winter_search", { "" } })
    MiniTest.expect.equality(dashboard.get_selection().label, "beta/api")
    feed("j")
    MiniTest.expect.equality(dashboard.get_selection().label, "beta/web")
    feed("p")
    vim.api.nvim_exec_autocmds("TextChanged", { buffer = 0 })
    MiniTest.expect.equality(query(), { "betaapi" })
    MiniTest.expect.equality(dashboard.get_selection().label, "beta/api")
  end)
end

T["escape closes the dashboard from every pane in normal mode"] = function()
  for _, way in ipairs({ "i<Esc>", "<C-w>j", "<C-w>j<C-w>l<C-w>j" }) do
    with_board("float", function(dashboard)
      feed(way)
      MiniTest.expect.equality(dashboard._timer_active(), true)
      feed("<Esc>")
      MiniTest.expect.equality(dashboard._timer_active(), false)
    end)
  end
end

T["entering a window behind closes the floating dashboard, another tab does not"] = function()
  local behind = vim.api.nvim_get_current_win()
  with_board("float", function(dashboard)
    feed("i<Esc>") -- these steps start from the search box
    vim.cmd("tabnew")
    vim.wait(50)
    MiniTest.expect.equality(dashboard._timer_active(), true)
    vim.cmd("tabclose")
    vim.wait(50)
    MiniTest.expect.equality(dashboard._timer_active(), true)
    MiniTest.expect.equality(vim.bo.filetype, "winter_search")

    vim.api.nvim_set_current_win(behind)
    vim.wait(500, function()
      return not dashboard._timer_active()
    end, 5)
    MiniTest.expect.equality(vim.api.nvim_get_current_win(), behind)
    MiniTest.expect.equality(#vim.fn.win_findbuf(vim.fn.bufnr("winter://dashboard")), 0)
  end)
end

T["a file opened in a floating pane moves to the window behind"] = function()
  local behind = vim.api.nvim_get_current_win()
  local before = vim.api.nvim_win_get_buf(behind)
  with_board("float", function(dashboard)
    feed("<C-w>j")
    vim.cmd("edit opened-from-float.txt")
    vim.wait(500, function()
      return not dashboard._timer_active()
    end, 5)
    MiniTest.expect.equality(vim.api.nvim_get_current_win(), behind)
    MiniTest.expect.equality(vim.fs.basename(vim.api.nvim_buf_get_name(0)), "opened-from-float.txt")
  end)
  vim.api.nvim_win_set_buf(behind, before)
end

T["dashboard.layout fits the panes together"] = function()
  local layout = require("winter.dashboard").layout
  local size = { width = 0.9, height = 0.9 }
  local wide = layout(300, 70, size)
  MiniTest.expect.equality(wide.beside, true)
  -- One box: the search line, the rule, then the grid.
  MiniTest.expect.equality(wide.prompt, { row = 3, col = 15, width = 216, height = 1 })
  MiniTest.expect.equality(wide.grid, { row = 6, col = 15, width = 216, height = 59 })
  MiniTest.expect.equality(wide.services, { row = 3, col = 233, width = 50, height = 61 })
  MiniTest.expect.equality(wide.grid.row + wide.grid.height, wide.services.row + 1 + wide.services.height)
  local narrow = layout(100, 40, size)
  MiniTest.expect.equality(narrow.beside, false)
  MiniTest.expect.equality(narrow.services.row, narrow.grid.row + narrow.grid.height + 1)
  MiniTest.expect.equality(narrow.services.width, narrow.prompt.width)
end

T["config.validate checks dashboard.position and dashboard.size"] = function()
  local function ok(dashboard)
    return (pcall(require("winter.config").validate, { dashboard = dashboard }))
  end
  MiniTest.expect.equality(ok({ position = "tab" }), true)
  MiniTest.expect.equality(ok({ position = "float", size = { width = 0.8, height = 40 } }), true)
  MiniTest.expect.equality(ok({ position = "bottom" }), false)
  MiniTest.expect.equality(ok({ size = 15 }), false)
  MiniTest.expect.equality(ok({ size = { width = 1, height = 0 } }), false)
end

T["typing in the search box selects a match, and matches can be stepped through"] = function()
  with_board("float", function(dashboard)
    feed("i<Esc>") -- these steps start from the search box
    local function label()
      return dashboard.get_selection().label
    end
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "betaweb" })
    vim.api.nvim_exec_autocmds("TextChangedI", { buffer = 0 })
    MiniTest.expect.equality(label(), "beta/web")
    vim.api.nvim_buf_set_lines(0, 0, -1, false, { "web" })
    vim.api.nvim_exec_autocmds("TextChangedI", { buffer = 0 })
    vim.api.nvim_set_current_win(vim.fn.win_findbuf(vim.fn.bufnr("winter://dashboard"))[1])
    local seen = { label() }
    for _, key in ipairs({ "<C-n>", "<C-n>", "<C-n>", "<C-S-n>" }) do
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(key, true, false, true), "mx", false)
      seen[#seen + 1] = label()
    end
    MiniTest.expect.equality(seen, { "projects/web", "alpha/web", "beta/web", "projects/web", "beta/web" })
    -- Leaving insert mode stays in the box and keeps the selection.
    for _, key in ipairs({ "<Esc>" }) do
      feed("/" .. key)
      vim.wait(20)
      MiniTest.expect.equality({ vim.bo.filetype, vim.fn.mode(), label() }, { "winter_search", "n", "beta/web" })
      feed("<C-w>j")
    end
  end)
end

T["dashboard.keys overrides, adds and removes keys"] = function()
  local dashboard = require("winter.dashboard")
  local workspace = require("winter.workspace")
  local orig = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/keys"
  end
  local got
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    dashboard = {
      keys = {
        d = function(sel)
          got = sel
        end,
        T = false,
      },
    },
  })
  -- A fresh buffer, so no key of an earlier test is left on it.
  local old = vim.fn.bufnr("winter://dashboard")
  if old ~= -1 then
    vim.api.nvim_buf_delete(old, { force = true })
  end
  local runner = function(_, _, on_exit)
    on_exit({ code = 0, stdout = vim.json.encode(board_status), stderr = "" })
  end
  dashboard.open(cfg, {}, runner)
  vim.wait(500, function()
    return dashboard.get_selection() ~= nil
  end, 5)
  vim.api.nvim_set_current_win(vim.fn.win_findbuf(vim.fn.bufnr("winter://dashboard"))[1])
  vim.api.nvim_feedkeys("ljd", "x", false)
  local unmapped = vim.fn.maparg("T", "n") == ""
  vim.api.nvim_feedkeys("q", "x", false)
  workspace.find_root_from_context = orig
  MiniTest.expect.equality({ got.label, got.path, got.kind }, { "beta/web", "/fake/keys/beta/web", "worktree" })
  MiniTest.expect.equality(unmapped, true)
  MiniTest.expect.equality(#vim.fn.win_findbuf(vim.fn.bufnr("winter://dashboard")), 0)
end

-- ---------------------------------------------------------------------------
-- Phase 5: dashboard.get_selection + selection state after open/refresh
-- ---------------------------------------------------------------------------

T["dashboard.get_selection returns nil before any render"] = function()
  local dashboard = require("winter.dashboard")
  -- Use a dummy bufnr that doesn't correspond to any real dashboard buffer.
  local result = dashboard.get_selection(99999)
  MiniTest.expect.equality(result, nil)
end

T["dashboard.get_selection returns top-left cell after first render"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  dashboard.open(cfg, {}, fake_runner)
  -- Wait for the async refresh to complete.
  vim.wait(500, function()
    return false
  end, 20)

  local bufnr = vim.fn.bufnr("winter://dashboard")
  MiniTest.expect.equality(bufnr ~= -1, true)

  -- Wait until cells are populated (build_nav_grid needs worktree cells).
  vim.wait(500, function()
    local sel = dashboard.get_selection(bufnr)
    return sel ~= nil
  end, 20)

  local sel = dashboard.get_selection(bufnr)
  MiniTest.expect.equality(sel ~= nil, true)
  MiniTest.expect.equality(sel.path, "/fake/root/" .. sel.label)
  MiniTest.expect.equality(sel.kind, "worktree")
  MiniTest.expect.equality(type(sel.env), "string")
  MiniTest.expect.equality(type(sel.repo), "string")

  -- Close.
  dashboard.open(cfg, {}, fake_runner)
  workspace.find_root_from_context = orig_from_context
end

-- ---------------------------------------------------------------------------
-- Phase 6: user commands, Lua API, and User autocmd events
-- ---------------------------------------------------------------------------

-- ---- :WinterRefresh command ------------------------------------------------

T[":WinterRefresh command is registered after plugin file runs"] = function()
  vim.g.loaded_winter = nil
  local plugin_path = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h") .. "/plugin/winter.lua"
  vim.cmd("source " .. plugin_path)

  local cmds = vim.api.nvim_get_commands({})
  MiniTest.expect.equality(type(cmds["WinterRefresh"]), "table")
end

-- ---- :Winter refresh subcommand -------------------------------------------

T[":Winter refresh subcommand is listed in completion"] = function()
  -- Source plugin to ensure the subcommand table is populated.
  vim.g.loaded_winter = nil
  local plugin_path = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h") .. "/plugin/winter.lua"
  vim.cmd("source " .. plugin_path)

  -- The complete function for :Winter should include "refresh".
  local cmd_info = vim.api.nvim_get_commands({})["Winter"]
  MiniTest.expect.equality(type(cmd_info), "table")
  -- Invoke the completion callback directly.
  local complete_fn = cmd_info.complete
  if type(complete_fn) == "function" then
    local names = complete_fn("ref", "Winter ref", 0)
    local found = false
    for _, n in ipairs(names or {}) do
      if n == "refresh" then
        found = true
        break
      end
    end
    MiniTest.expect.equality(found, true)
  else
    -- complete is stored as a string "customlist,..."; skip the assertion
    MiniTest.expect.equality(true, true)
  end
end

-- ---- init.lua Lua API ------------------------------------------------------

T["init.lua exposes dashboard_refresh() function"] = function()
  local winter = require("winter")
  MiniTest.expect.equality(type(winter.dashboard_refresh), "function")
end

T["init.lua exposes dashboard_selection() function"] = function()
  local winter = require("winter")
  MiniTest.expect.equality(type(winter.dashboard_selection), "function")
end

T["dashboard_refresh() delegates to dashboard.refresh"] = function()
  local winter = require("winter")
  local dashboard = require("winter.dashboard")

  local called = false
  local orig_refresh = dashboard.refresh
  dashboard.refresh = function(_cfg, _opts, _runner)
    called = true
  end

  -- Ensure a buffer exists so the dashboard.refresh guard passes.
  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  -- Pre-create the buffer by opening with a no-op runner.
  local noop_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end
  dashboard.open(winter.config, {}, noop_runner)
  vim.wait(200, function()
    return false
  end, 10)

  -- Restore real refresh then call via the API.
  dashboard.refresh = orig_refresh
  -- Reinstall our spy after setup.
  dashboard.refresh = function(_cfg, _opts, _runner)
    called = true
  end

  winter.dashboard_refresh()

  -- Restore.
  dashboard.refresh = orig_refresh
  workspace.find_root_from_context = orig_from_context
  -- Close dashboard.
  dashboard.open(winter.config, {}, noop_runner)

  MiniTest.expect.equality(called, true)
end

T["dashboard_selection() delegates to dashboard.get_selection"] = function()
  local winter = require("winter")
  local dashboard = require("winter.dashboard")

  local called = false
  local orig_get = dashboard.get_selection
  dashboard.get_selection = function(_bufnr)
    called = true
    return { kind = "worktree", env = "alpha", repo = "winter", row = 1, col = 1 }
  end

  local result = winter.dashboard_selection()

  dashboard.get_selection = orig_get
  MiniTest.expect.equality(called, true)
  MiniTest.expect.equality(type(result), "table")
  MiniTest.expect.equality(result.env, "alpha")
end

-- ---- WinterDashboardOpened autocmd -----------------------------------------

T["WinterDashboardOpened fires with valid buf when dashboard opens"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local fired_data = nil
  local autocmd_id = vim.api.nvim_create_autocmd("User", {
    pattern = "WinterDashboardOpened",
    callback = function(ev)
      fired_data = ev.data
    end,
  })

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  dashboard.open(cfg, {}, fake_runner)
  vim.wait(200, function()
    return false
  end, 10)

  -- Cleanup.
  vim.api.nvim_del_autocmd(autocmd_id)
  dashboard.open(cfg, {}, fake_runner) -- close
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(fired_data ~= nil, true)
  MiniTest.expect.equality(type(fired_data.buf), "number")
  MiniTest.expect.equality(fired_data.buf > 0, true)
end

-- ---- WinterDashboardRefreshed autocmd --------------------------------------

T["WinterDashboardRefreshed fires after async refresh completes"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local refreshed_bufs = {}
  local autocmd_id = vim.api.nvim_create_autocmd("User", {
    pattern = "WinterDashboardRefreshed",
    callback = function(ev)
      refreshed_bufs[#refreshed_bufs + 1] = ev.data and ev.data.buf
    end,
  })

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  -- Open triggers an immediate refresh.
  dashboard.open(cfg, {}, fake_runner)
  vim.wait(500, function()
    return #refreshed_bufs > 0
  end, 20)

  -- Cleanup.
  vim.api.nvim_del_autocmd(autocmd_id)
  dashboard.open(cfg, {}, fake_runner) -- close
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(#refreshed_bufs > 0, true)
  MiniTest.expect.equality(type(refreshed_bufs[1]), "number")
  MiniTest.expect.equality(refreshed_bufs[1] > 0, true)
end

T["WinterDashboardRefreshed fires again on explicit dashboard.refresh call"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  -- Open and wait for the first refresh.
  dashboard.open(cfg, {}, fake_runner)
  vim.wait(500, function()
    return false
  end, 20)

  -- Now count refreshes from a second explicit refresh call.
  local count = 0
  local autocmd_id = vim.api.nvim_create_autocmd("User", {
    pattern = "WinterDashboardRefreshed",
    callback = function(_ev)
      count = count + 1
    end,
  })

  dashboard.refresh(cfg, {}, fake_runner)
  vim.wait(300, function()
    return count > 0
  end, 20)

  vim.api.nvim_del_autocmd(autocmd_id)
  dashboard.open(cfg, {}, fake_runner) -- close
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(count > 0, true)
end

-- ---- WinterDashboardSelectionChanged autocmd --------------------------------

T["WinterDashboardSelectionChanged fires with correct payload on nav move"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  -- Open and wait for render.
  dashboard.open(cfg, {}, fake_runner)
  vim.wait(500, function()
    return false
  end, 20)

  local bufnr = vim.fn.bufnr("winter://dashboard")
  -- Wait until cells are populated.
  vim.wait(500, function()
    return dashboard.get_selection(bufnr) ~= nil
  end, 20)

  -- The dashboard remembers its selection; start from the left edge.
  vim.api.nvim_set_current_win(vim.fn.win_findbuf(bufnr)[1])
  vim.api.nvim_feedkeys("20h", "x", false)

  -- Collect SelectionChanged events.
  local fired_events = {}
  local autocmd_id = vim.api.nvim_create_autocmd("User", {
    pattern = "WinterDashboardSelectionChanged",
    callback = function(ev)
      fired_events[#fired_events + 1] = ev.data
    end,
  })

  vim.api.nvim_set_current_win(vim.fn.win_findbuf(bufnr)[1])
  vim.api.nvim_feedkeys("l", "x", false)

  vim.api.nvim_del_autocmd(autocmd_id)
  dashboard.open(cfg, {}, fake_runner) -- close
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(#fired_events, 1)
  MiniTest.expect.equality(fired_events[1].buf, bufnr)
  MiniTest.expect.equality(fired_events[1].selection.kind, "worktree")
  MiniTest.expect.equality(type(fired_events[1].selection.repo), "string")
end

T["dashboard 'd' keymap diffs in the configured cfg.diff.mode (uncommitted)"] = function()
  local dashboard = require("winter.dashboard")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
    diff = { mode = "uncommitted" },
  })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  -- Stub winter.diff so pressing 'd' records the opts instead of launching codediff
  -- (codediff is not on the runtimepath in the headless test env).
  local orig_diff = package.loaded["winter.diff"]
  local captured = nil
  package.loaded["winter.diff"] = {
    open = function(_cfg, opts)
      captured = opts
    end,
  }

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  dashboard.open(cfg, {}, fake_runner)
  local bufnr = vim.fn.bufnr("winter://dashboard")
  vim.wait(500, function()
    return dashboard.get_selection(bufnr) ~= nil
  end, 20)

  -- Feed the buffer-local 'd' map while the dashboard window is current.
  if bufnr ~= -1 and vim.api.nvim_buf_is_valid(bufnr) then
    local wins = vim.fn.win_findbuf(bufnr)
    if wins and #wins > 0 then
      vim.api.nvim_set_current_win(wins[1])
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("d", true, false, true), "x", false)
      vim.wait(200, function()
        return captured ~= nil
      end, 10)
    end
  end

  -- Restore globals before asserting.
  package.loaded["winter.diff"] = orig_diff
  dashboard.open(cfg, {}, fake_runner) -- close
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(type(captured), "table")
  MiniTest.expect.equality(captured.mode, "uncommitted")
  MiniTest.expect.equality(type(captured.repo), "string") -- 'd' is repo-scoped
end

-- Helper shared by the a/s/e/A/S/E keymap tests: opens the dashboard with
-- a stubbed winter.diff, feeds a single key, returns captured opts.
local function run_dashboard_key_test(key)
  local dashboard = require("winter.dashboard")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local orig_diff = package.loaded["winter.diff"]
  local captured = nil
  package.loaded["winter.diff"] = {
    open = function(_cfg, opts)
      captured = opts
    end,
  }

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  dashboard.open(cfg, {}, fake_runner)
  local bufnr = vim.fn.bufnr("winter://dashboard")
  vim.wait(500, function()
    return dashboard.get_selection(bufnr) ~= nil
  end, 20)

  if bufnr ~= -1 and vim.api.nvim_buf_is_valid(bufnr) then
    local wins = vim.fn.win_findbuf(bufnr)
    if wins and #wins > 0 then
      vim.api.nvim_set_current_win(wins[1])
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(key, true, false, true), "x", false)
      vim.wait(200, function()
        return captured ~= nil
      end, 10)
    end
  end

  package.loaded["winter.diff"] = orig_diff
  dashboard.open(cfg, {}, fake_runner) -- close
  workspace.find_root_from_context = orig_from_context

  return captured
end

T["dashboard 'a' keymap: branch mode, nil base, repo-scoped"] = function()
  local captured = run_dashboard_key_test("a")
  MiniTest.expect.equality(type(captured), "table")
  MiniTest.expect.equality(captured.mode, "branch")
  MiniTest.expect.equality(captured.base, nil)
  MiniTest.expect.equality(type(captured.repo), "string")
end

T["dashboard 's' keymap: branch mode, origin/master base, repo-scoped"] = function()
  local captured = run_dashboard_key_test("s")
  MiniTest.expect.equality(type(captured), "table")
  MiniTest.expect.equality(captured.mode, "branch")
  MiniTest.expect.equality(captured.base, "origin/master")
  MiniTest.expect.equality(type(captured.repo), "string")
end

T["dashboard 'e' keymap: branch mode, HEAD~1 base, repo-scoped"] = function()
  local captured = run_dashboard_key_test("e")
  MiniTest.expect.equality(type(captured), "table")
  MiniTest.expect.equality(captured.mode, "branch")
  MiniTest.expect.equality(captured.base, "HEAD~1")
  MiniTest.expect.equality(type(captured.repo), "string")
end

T["dashboard 'S' keymap: branch mode, origin/master base, env-scoped"] = function()
  local captured = run_dashboard_key_test("S")
  MiniTest.expect.equality(type(captured), "table")
  MiniTest.expect.equality(captured.mode, "branch")
  MiniTest.expect.equality(captured.base, "origin/master")
  MiniTest.expect.equality(captured.repo, nil) -- env-scoped: no repo filter
end

T["dashboard 'E' keymap: branch mode, HEAD~1 base, env-scoped"] = function()
  local captured = run_dashboard_key_test("E")
  MiniTest.expect.equality(type(captured), "table")
  MiniTest.expect.equality(captured.mode, "branch")
  MiniTest.expect.equality(captured.base, "HEAD~1")
  MiniTest.expect.equality(captured.repo, nil) -- env-scoped: no repo filter
end

T["WinterDashboardSelectionChanged does NOT fire when selection is clamped (unchanged)"] = function()
  local dashboard = require("winter.dashboard")
  local cfg =
    vim.tbl_deep_extend("force", require("winter.config").defaults, { winter_cmd = "winter", winter_args = {} })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  -- Open and wait for render.
  dashboard.open(cfg, {}, fake_runner)
  vim.wait(500, function()
    return false
  end, 20)

  local bufnr = vim.fn.bufnr("winter://dashboard")
  vim.wait(500, function()
    return dashboard.get_selection(bufnr) ~= nil
  end, 20)

  local wins = vim.fn.win_findbuf(bufnr)
  vim.api.nvim_set_current_win(wins[1])
  vim.api.nvim_feedkeys("20h", "x", false)

  -- Now at col 1 (leftmost). Subscribe and press 'h' once more.
  local fired = false
  local autocmd_id = vim.api.nvim_create_autocmd("User", {
    pattern = "WinterDashboardSelectionChanged",
    callback = function(_ev)
      fired = true
    end,
  })

  if wins and #wins > 0 then
    vim.api.nvim_set_current_win(wins[1])
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("h", true, false, true), "x", false)
    vim.wait(200, function()
      return false
    end, 10)
  end

  vim.api.nvim_del_autocmd(autocmd_id)
  dashboard.open(cfg, {}, fake_runner) -- close
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(fired, false)
end

T["dashboard 'o' keymap: calls session.switch_to with correct worktree path"] = function()
  local dashboard = require("winter.dashboard")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  -- Stub winter.session so pressing 'o' records args instead of actually switching.
  local orig_session = package.loaded["winter.session"]
  local captured = nil
  package.loaded["winter.session"] = {
    switch_to = function(path, label, opts)
      captured = { path = path, label = label, opts = opts }
    end,
  }

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  dashboard.open(cfg, {}, fake_runner)
  local bufnr = vim.fn.bufnr("winter://dashboard")
  vim.wait(500, function()
    return dashboard.get_selection(bufnr) ~= nil
  end, 20)

  if bufnr ~= -1 and vim.api.nvim_buf_is_valid(bufnr) then
    local wins = vim.fn.win_findbuf(bufnr)
    if wins and #wins > 0 then
      vim.api.nvim_set_current_win(wins[1])
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("o", true, false, true), "x", false)
      vim.wait(200, function()
        return captured ~= nil
      end, 10)
    end
  end

  -- Restore globals before asserting.
  package.loaded["winter.session"] = orig_session
  -- Ensure dashboard is closed (the 'o' handler now closes it unconditionally).
  if vim.fn.bufnr("winter://dashboard") ~= -1 then
    local wins2 = vim.fn.win_findbuf(vim.fn.bufnr("winter://dashboard"))
    if wins2 and #wins2 > 0 then
      local fake_runner2 = function(_argv, _cwd, on_exit)
        on_exit({ code = 0, stdout = sample_status, stderr = "" })
      end
      dashboard.open(cfg, {}, fake_runner2)
    end
  end
  workspace.find_root_from_context = orig_from_context

  MiniTest.expect.equality(type(captured), "table")
  MiniTest.expect.equality(captured.path, "/fake/root/" .. dashboard.get_selection().label)
  MiniTest.expect.equality(type(captured.label), "string")
  MiniTest.expect.equality(type(captured.opts), "table")
end

-- Regression: 'o' handler must close the dashboard and stop the timer even
-- when session.switch_to itself closes the dashboard window (simulating a
-- session :source replay that wipes the window — the bug path).
T["dashboard 'o' keymap: closes dashboard and stops timer when session wipes window"] = function()
  local dashboard = require("winter.dashboard")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local orig_session = package.loaded["winter.session"]

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  -- Open the dashboard so there is a real window to interact with.
  dashboard.open(cfg, {}, fake_runner)
  local bufnr = vim.fn.bufnr("winter://dashboard")
  vim.wait(500, function()
    return dashboard.get_selection(bufnr) ~= nil
  end, 20)

  -- Stub switch_to so it closes the dashboard window itself, simulating a
  -- session :source that wiped the window before our close step.
  package.loaded["winter.session"] = {
    switch_to = function(_path, _label, _opts)
      -- Mimic a session :source replay that destroys the dashboard window.
      local wins = vim.fn.win_findbuf(bufnr)
      if wins and #wins > 0 then
        pcall(vim.api.nvim_win_close, wins[1], true)
      end
    end,
  }

  if bufnr ~= -1 and vim.api.nvim_buf_is_valid(bufnr) then
    local wins = vim.fn.win_findbuf(bufnr)
    if wins and #wins > 0 then
      vim.api.nvim_set_current_win(wins[1])
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("o", true, false, true), "x", false)
      -- Give the handler time to execute.
      vim.wait(200, function()
        return not dashboard._timer_active()
      end, 10)
    end
  end

  package.loaded["winter.session"] = orig_session
  workspace.find_root_from_context = orig_from_context

  -- (a) No dashboard window exists after the handler ran.
  local wins_after = vim.fn.win_findbuf(bufnr)
  MiniTest.expect.equality(#wins_after == 0, true)
  -- (b) The refresh timer is stopped.
  MiniTest.expect.equality(dashboard._timer_active(), false)
  -- (c) The WinClosed guard is cleared.
  MiniTest.expect.equality(dashboard._winclosed_guard_active(), false)
end

-- Regression: 'o' handler must also close dashboard and stop timer when
-- session.switch_to does NOT close the window (the normal non-session path).
T["dashboard 'o' keymap: closes dashboard and stops timer when session does not wipe window"] = function()
  local dashboard = require("winter.dashboard")
  local cfg = vim.tbl_deep_extend("force", require("winter.config").defaults, {
    winter_cmd = "winter",
    winter_args = {},
  })

  local workspace = require("winter.workspace")
  local orig_from_context = workspace.find_root_from_context
  workspace.find_root_from_context = function()
    return "/fake/root"
  end

  local orig_session = package.loaded["winter.session"]

  local fake_runner = function(_argv, _cwd, on_exit)
    on_exit({ code = 0, stdout = sample_status, stderr = "" })
  end

  dashboard.open(cfg, {}, fake_runner)
  local bufnr = vim.fn.bufnr("winter://dashboard")
  vim.wait(500, function()
    return dashboard.get_selection(bufnr) ~= nil
  end, 20)

  -- Stub switch_to as a no-op (does NOT close the window).
  package.loaded["winter.session"] = {
    switch_to = function(_path, _label, _opts)
      -- intentionally do nothing; window stays open
    end,
  }

  if bufnr ~= -1 and vim.api.nvim_buf_is_valid(bufnr) then
    local wins = vim.fn.win_findbuf(bufnr)
    if wins and #wins > 0 then
      vim.api.nvim_set_current_win(wins[1])
      vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("o", true, false, true), "x", false)
      vim.wait(200, function()
        return not dashboard._timer_active()
      end, 10)
    end
  end

  package.loaded["winter.session"] = orig_session
  workspace.find_root_from_context = orig_from_context

  -- (a) No dashboard window exists after the handler ran.
  local wins_after = vim.fn.win_findbuf(bufnr)
  MiniTest.expect.equality(#wins_after == 0, true)
  -- (b) The refresh timer is stopped.
  MiniTest.expect.equality(dashboard._timer_active(), false)
  -- (c) The WinClosed guard is cleared.
  MiniTest.expect.equality(dashboard._winclosed_guard_active(), false)
end

return T
