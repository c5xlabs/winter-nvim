local expect = MiniTest.expect
local T = MiniTest.new_set()

local worktrees = require("winter.pickers.worktrees")
local workspaces = require("winter.pickers.workspaces")

T["a worktree's preview shows its branch, changes and commits"] = function()
  local out = worktrees.build_preview(
    "/ws/alpha/api",
    { "## alpha...origin/feature [ahead 3]", " M a.lua", "?? b.lua" },
    { { hash = "abc123", age = "2 days ago", subject = "fix: a thing" } }
  )
  expect.equality(out.lines, {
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
  for _, span in ipairs(out.spans) do
    expect.equality(span[3] <= #out.lines[span[1] + 1], true)
  end
  local failed = worktrees.build_preview("/gone", nil, nil).lines
  expect.equality(failed[#failed], "git status failed here")
end

T["workspaces are found below the configured directories, skipping hidden, bulky, deep and nested ones"] = function()
  local tmp = vim.fn.resolve(vim.fn.tempname())
  for _, dir in ipairs({ "one", "a/two", "one/alpha/winter", ".cache/x", "node_modules/y", "a/b/c/deep" }) do
    vim.fn.mkdir(tmp .. "/" .. dir .. "/.winter", "p")
    vim.fn.writefile({}, tmp .. "/" .. dir .. "/.winter/config.toml")
  end
  vim.fn.mkdir(tmp .. "/no-config/.winter", "p")
  local result = vim.system(workspaces.build_find_argv({ dirs = { tmp }, depth = 3 }), { text = true }):wait()
  local roots = workspaces.parse_roots(vim.split(result.stdout, "\n", { trimempty = true }))
  vim.fn.delete(tmp, "rf")
  expect.equality(roots, { tmp .. "/a/two", tmp .. "/one" })
end

T["a workspace is named after its remote"] = function()
  expect.equality({ workspaces.repo_name("git@github.com:me/ws.git", "/x/dir") }, { "ws", "me" })
  expect.equality({ workspaces.repo_name("https://github.com/me/ws", "/x/dir") }, { "ws", "me" })
  expect.equality(workspaces.repo_name(nil, "/x/dir"), "dir")
end

T["a workspace's preview draws the heatmap and what needs attention"] = function()
  local out = workspaces.build_preview({
    name = "ws",
    owner = "me",
    root = "/x/ws",
    git = { "# branch.head main", "# branch.ab +1 -0" },
    status = {
      environments = {
        { name = "alpha", port_base = 7020, worktrees = { { repo = "api", dirty = 2 }, { repo = "web" } } },
        { name = "b", feature_branch = "feat/x", worktrees = { { repo = "web", behind = 3 } } },
      },
      projects = { { repo = "api" }, { repo = "web" } },
      standalones = { { repo = "canon" } },
    },
    log = { { hash = "abc", age = "now", subject = "feat: x" } },
  })
  local text = table.concat(out.lines, "\n")
  for _, expected in ipairs({
    "❄ ws  me",
    "/x/ws  main  +1",
    "2 environments  ·  2 projects  ·  1 standalone",
    "alpha  ■ □  :7020",
    "b        ■   feat/x",
    "Needs attention (2)",
    "alpha/api  2 files",
    "b/web      -3",
    "abc feat: x  now",
  }) do
    expect.equality({ expected, text:find(expected, 1, true) ~= nil }, { expected, true })
  end
  local unreadable = workspaces.build_preview({ name = "ws", root = "/x/ws", err = "bad config" })
  expect.equality(unreadable.lines[#unreadable.lines], "bad config")
end

return T
