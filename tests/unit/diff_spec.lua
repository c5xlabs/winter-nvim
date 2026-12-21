local expect = MiniTest.expect
local T = MiniTest.new_set()

local diff = require("winter.diff")
local fakes = require("support.fakes")

local status = {
  environments = {
    {
      name = "epsilon",
      worktrees = {
        { repo = "winter", main_branch = "master" },
        { repo = "winter-nvim" },
        { repo = "winter-context", main_branch = "main" },
      },
    },
    { name = "alpha", worktrees = { { repo = "winter", main_branch = "master" } } },
  },
}

local function everywhere()
  return true
end

local function worktrees(opts, exists)
  return diff.worktrees(status, vim.tbl_extend("force", { workspace_root = "/ws" }, opts), exists or everywhere)
end

T["an environment's worktrees are those on disk, of one repo when asked"] = function()
  expect.equality(
    vim.tbl_map(function(w)
      return w.label
    end, worktrees({ env = "epsilon" })),
    { "epsilon/winter", "epsilon/winter-nvim", "epsilon/winter-context" }
  )
  expect.equality(worktrees({ env = "epsilon", repo = "winter-context" }), {
    { root = "/ws/epsilon/winter-context", label = "epsilon/winter-context", main_branch = "main" },
  })
  expect.equality(#worktrees({ env = "epsilon" }, function(path)
    return not path:find("nvim")
  end), 2)
  expect.equality(worktrees({ env = "nope" }), {})
end

T["a branch diff compares HEAD with each repo's main branch, or a given base"] = function()
  local found = worktrees({ env = "epsilon" })
  expect.equality(
    vim.tbl_map(function(spec)
      return spec.base
    end, diff.branch_specs(found)),
    { "origin/master", "origin/master", "origin/main" }
  )
  local specs = diff.branch_specs(found, "HEAD~1")
  expect.equality(
    specs[3],
    { root = "/ws/epsilon/winter-context", base = "HEAD~1", target = "HEAD", label = "epsilon/winter-context" }
  )
  expect.equality(diff.uncommitted_roots(found)[2], { root = "/ws/epsilon/winter-nvim", label = "epsilon/winter-nvim" })
end

---Run `fn` with a fake codediff that records what it is asked, and a temporary
--- workspace with alpha/winter on disk.
local function with_codediff(fn)
  local asked = {}
  local fake = {
    diff_repos = function(specs, opts)
      asked[#asked + 1] = { "branch", specs, opts }
    end,
    diff_repos_uncommitted = function(roots, opts)
      asked[#asked + 1] = { "uncommitted", roots, opts }
    end,
  }
  local root = vim.fn.resolve(vim.fn.tempname())
  vim.fn.mkdir(root .. "/alpha/winter", "p")
  package.loaded.codediff = fake
  local ok, err = pcall(fn, root, asked)
  package.loaded.codediff = nil
  vim.fn.delete(root, "rf")
  if not ok then
    error(err, 0)
  end
end

local function deps(routes)
  local config = vim.tbl_deep_extend("force", require("winter.config").defaults, { diff = { layout = "inline" } })
  return { config = config, cli = fakes.clients(fakes.runner(routes)).cli }
end

T["open reads the status and hands the worktrees to codediff, in each mode"] = function()
  with_codediff(function(root, asked)
    local opened = {}
    local group = vim.api.nvim_create_augroup("test_diff_opened", { clear = true })
    vim.api.nvim_create_autocmd("User", {
      group = group,
      pattern = "WinterDiffOpened",
      callback = function(event)
        opened[#opened + 1] = event.data
      end,
    })
    -- A dirty workspace exits 1, with a document all the same.
    local d = deps({ { "workspace status", { code = 1, stdout = vim.json.encode(status) } } })
    for _, mode in ipairs({ "branch", "uncommitted", "staged" }) do
      diff.open(d, { env = "alpha", mode = mode, root = root })
    end
    vim.api.nvim_del_augroup_by_id(group)
    expect.equality(
      vim.tbl_map(function(call)
        return call[1]
      end, asked),
      { "branch", "uncommitted", "uncommitted" }
    )
    expect.equality(
      asked[1][2],
      { { root = root .. "/alpha/winter", base = "origin/master", target = "HEAD", label = "alpha/winter" } }
    )
    expect.equality(asked[1][3], { layout = "inline" })
    expect.equality(opened[2], { env = "alpha", mode = "uncommitted" })
  end)
end

T["open uses a status it is given, without reading it again"] = function()
  with_codediff(function(root, asked)
    local d = deps({})
    diff.open(d, { env = "alpha", mode = "branch", root = root, status = status })
    vim.wait(200, function()
      return #asked > 0
    end, 5)
    expect.equality(#asked, 1)
    expect.equality(#d.cli.runner.calls, 0)
  end)
end

T["open says why it cannot diff"] = function()
  local notes = {}
  local notify = vim.notify
  vim.notify = function(message, level)
    notes[#notes + 1] = { message, level }
  end
  local ok, err = pcall(function()
    -- Without codediff.
    diff.open(deps({}), { env = "alpha", root = "/ws" })
    with_codediff(function(root, asked)
      diff.open(deps({}), { env = "alpha", mode = "sideways", root = root })
      diff.open(deps({ { "workspace status", { code = 2, stderr = "broken" } } }), { env = "alpha", root = root })
      diff.open(deps({ { "workspace status", fakes.prints(status) } }), { env = "nope", root = root })
      expect.equality(asked, {})
    end)
  end)
  vim.notify = notify
  expect.equality({ ok, err }, { true })
  expect.equality(notes[1][1]:find("codediff not found", 1, true) ~= nil, true)
  expect.equality(notes[2][1]:find("invalid mode", 1, true) ~= nil, true)
  expect.equality(notes[3][1]:find("broken", 1, true) ~= nil, true)
  expect.equality(notes[4][1]:find("no worktree dirs", 1, true) ~= nil, true)
end

return T
