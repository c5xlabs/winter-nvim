-- Documents the CLI and git would print, shared by the specs.

local M = {}

-- Two environments of two repos, a source checkout and a standalone.
M.board_status = {
  environments = {
    {
      name = "alpha",
      worktrees = { { repo = "api", main_branch = "main" }, { repo = "web", dirty = 1 } },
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

M.services = {
  envs = {
    { env = "workspace", services = { { name = "db", state = "stopped" } } },
    {
      env = "alpha",
      services = { { name = "api", state = "running" }, { name = "web", state = "stopped" } },
    },
  },
}

---What `workspace inspect worktrees --json` prints for a workspace at `root`.
---@param root string
---@return table[]
function M.worktrees(root)
  return {
    { kind = "worktree", env = "alpha", repo = "api", label = "alpha/api", path = root .. "/alpha/api" },
    { kind = "standalone", name = "canon", label = "canon", path = root .. "/canon" },
  }
end

M.porcelain = {
  "# branch.oid abc",
  "# branch.head main",
  "# branch.ab +2 -1",
  "1 .M N... 100644 100644 100644 a a file",
  "? new",
}

return M
