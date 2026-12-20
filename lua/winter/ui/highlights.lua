---@mod winter.ui.highlights The plugin's highlight groups
---@brief [[
--- Every group is set with `default = true`, so a theme or the user's config wins.
--- Status colors link to Diagnostic* groups, which themes rarely give a background.
--- The blues are those of winter's own dashboard; its pale ones need a dark
--- background, so a light one gets darker blues.
---@brief ]]

local M = {}

-- Groups that follow the theme.
local LINKS = {
  WinterDashAhead = "DiagnosticOk",
  WinterDashBehind = "DiagnosticWarn",
  WinterDashDirty = "DiagnosticError",
  WinterDashDiverged = "DiagnosticInfo",
  WinterDashBadge = "Special",
  WinterDashClean = "Comment",
  -- The search line and its count follow the pickers.
  WinterDashPrompt = "SnacksPickerPrompt",
  WinterDashTotals = "SnacksPickerTotals",
}

-- Groups of fixed colors, for a dark background and for a light one.
local PALETTE = {
  WinterDashSection = { dark = { fg = "#9bd7fa", bold = true }, light = { fg = "#1258c4", bold = true } },
  WinterDashHeader = { dark = { fg = "#cdebfc", bold = true }, light = { fg = "#1258c4", bold = true } },
  WinterDashUnborn = { dark = { fg = "#ff8700" }, light = { fg = "#ff8700" } },
  WinterDashSelection = { dark = { bg = "#1258c4" }, light = { bg = "#9bd7fa" } },
  WinterDashSelectionInactive = { dark = { bg = "#23406b" }, light = { bg = "#cdebfc" } },
  WinterDashRow = { dark = { bg = "#34405c" }, light = { bg = "#d5deea" } },
  WinterDashMatch = { dark = { bg = "#1d3557" }, light = { bg = "#e4f4fd" } },
  -- The border and title of the pane that has the keyboard.
  WinterDashFocus = { dark = { fg = "#38b0f5", bold = true }, light = { fg = "#0b6fae", bold = true } },
  WinterDashBackdrop = { dark = { bg = "#000000" }, light = { bg = "#000000" } },
  WinterDashCursor = { dark = { blend = 100, nocombine = true }, light = { blend = 100, nocombine = true } },
}

---A color scaled toward black.
---@param rgb integer
---@param factor number
---@return string
function M.shade(rgb, factor)
  local channels = {}
  for index, shift in ipairs({ 16, 8, 0 }) do
    channels[index] = math.floor(bit.band(bit.rshift(rgb, shift), 0xff) * factor + 0.5)
  end
  return ("#%02x%02x%02x"):format(unpack(channels))
end

---Define the groups.
---@param opts { inactive_shade: { dark: number, light: number } } how much darker panes without the keyboard are
function M.setup(opts)
  local background = vim.o.background == "light" and "light" or "dark"
  for group, target in pairs(LINKS) do
    vim.api.nvim_set_hl(0, group, { link = target, default = true })
  end
  for group, colors in pairs(PALETTE) do
    vim.api.nvim_set_hl(0, group, vim.tbl_extend("force", colors[background], { default = true }))
  end
  -- Panes without the keyboard: the theme's float, a shade darker.
  local float = vim.api.nvim_get_hl(0, { name = "NormalFloat", link = false })
  local inactive = { link = "NormalFloat", default = true }
  if float.bg then
    inactive = { fg = float.fg, bg = M.shade(float.bg, opts.inactive_shade[background]), default = true }
  end
  vim.api.nvim_set_hl(0, "WinterDashInactive", inactive)
end

return M
