---@mod winter.core.workspace Workspace root discovery
---@brief [[
--- A workspace root is the nearest ancestor with `.winter/config.toml`, as the CLI
--- finds it. `find_root_from_context` asks from the current buffer's directory,
--- then from cwd, so that every feature finds the same one.
---@brief ]]

local M = {}

---Walk up from `start_path` to find the winter workspace root.
---
--- Returns nil outside a winter workspace.
---
---@param start_path string absolute path to start searching from (a file path or directory)
---@return string|nil root absolute path to the workspace root, or nil
function M.find_root(start_path)
  -- Normalise: if start_path is a file, begin from its parent directory.
  local dir = start_path
  if vim.fn.isdirectory(dir) == 0 then
    dir = vim.fn.fnamemodify(dir, ":h")
  end

  -- Walk up, stopping at the filesystem root.
  local prev = nil
  while dir ~= prev do
    -- The config file, as the CLI does: services leave a .winter of their own, with only
    -- logs and state, in the environments.
    if vim.fn.filereadable(dir .. "/.winter/config.toml") == 1 then
      return dir
    end
    prev = dir
    dir = vim.fn.fnamemodify(dir, ":h")
  end

  return nil
end

---@type { root: string, buf: integer }|nil
local pinned

---Make `root` the context workspace for the buffer that is current now.
---@param root string
function M.pin(root)
  pinned = { root = root, buf = vim.api.nvim_get_current_buf() }
end

---Discover the workspace root from the current Neovim editor context.
---
--- Tries the current buffer's file directory first — so a buffer open inside a
--- feature-environment worktree always resolves the correct root even when cwd
--- happens to be somewhere else. Falls back to `vim.fn.getcwd()` when the
--- buffer has no associated path (e.g. an unnamed scratch buffer).
---
--- A workspace just picked with `pin` wins while the same buffer stays current
--- and cwd stays inside it: that buffer may belong to the workspace left behind.
---
--- Both the worktrees and diff features call this so root-discovery is
--- consistent across the plugin.
---
---@return string|nil root absolute path to the workspace root, or nil
function M.find_root_from_context()
  if pinned and pinned.buf == vim.api.nvim_get_current_buf() then
    local cwd = vim.fn.getcwd()
    if cwd == pinned.root or vim.startswith(cwd, pinned.root .. "/") then
      return pinned.root
    end
  end
  local buf_name = vim.api.nvim_buf_get_name(0)
  if buf_name ~= "" then
    local root = M.find_root(vim.fn.fnamemodify(buf_name, ":p:h"))
    if root then
      return root
    end
  end
  return M.find_root(vim.fn.getcwd())
end

return M
