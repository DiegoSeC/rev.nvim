local M = {}

-- Defaults; setup() merges the user's options over these.
M.config = {
  -- Command started by :RevToggle, e.g. "claude", "opencode", "pi".
  tool = "claude",
  -- Colors for rev's comment highlights. nil uses the active colorscheme;
  -- "catppuccin" uses the default Catppuccin (Mocha) colors. See M.themes.
  theme = nil,
}

-- Built-in theme colors. Each theme gives the text color of comments ("info")
-- and the dimmer color of their subtitles ("comment").
M.themes = {
  catppuccin = {
    info = "#89b4fa", -- Catppuccin Mocha blue
    comment = "#9399b2", -- Catppuccin Mocha overlay2
  },
}

-- Required plugins: module name -> repository, for the install hint.
M.dependencies = {
  snacks = "folke/snacks.nvim",
  codediff = "esmuellert/codediff.nvim",
}

--- Returns the list of required dependencies that cannot be loaded.
---@return string[] missing module names
function M.missing_dependencies()
  local missing = {}
  for mod in pairs(M.dependencies) do
    if not pcall(require, mod) then
      table.insert(missing, mod)
    end
  end
  table.sort(missing)
  return missing
end

--- Returns the colors of the configured theme, or nil to use the colorscheme.
---@return {info: string, comment: string}|nil
function M.theme_colors()
  local theme = M.config.theme
  if theme == nil then
    return nil
  end
  return M.themes[theme]
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})

  if M.config.theme ~= nil and not M.themes[M.config.theme] then
    local names = vim.tbl_keys(M.themes)
    table.sort(names)
    vim.notify(
      ("rev: unknown theme '%s' (available: %s)"):format(M.config.theme, table.concat(names, ", ")),
      vim.log.levels.WARN
    )
  end

  -- plugin/rev.lua may have defined the highlights before this ran.
  require("rev.marks").define_highlight()

  local missing = M.missing_dependencies()
  if #missing > 0 then
    local lines = { "rev: missing required plugins:" }
    for _, mod in ipairs(missing) do
      table.insert(lines, ("  - %s (%s)"):format(mod, M.dependencies[mod]))
    end
    vim.notify(table.concat(lines, "\n"), vim.log.levels.ERROR)
  end
end

return M
