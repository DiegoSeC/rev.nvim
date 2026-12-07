-- :checkhealth rev
local M = {}

-- vim.health replaced the health.report_* functions in Neovim 0.10; support both.
local h = vim.health or require("health")
local start = h.start or h.report_start
local ok = h.ok or h.report_ok
local warn = h.warn or h.report_warn
local err = h.error or h.report_error

function M.check()
  start("rev")

  if vim.fn.has("nvim-0.9") == 1 then
    ok("Neovim version is 0.9 or newer")
  else
    err("Neovim 0.9 or newer is required")
  end

  local rev = require("rev")
  local missing = rev.missing_dependencies()
  if #missing == 0 then
    ok("Required plugins found: snacks.nvim, codediff.nvim")
  else
    for _, mod in ipairs(missing) do
      err(("Missing required plugin: %s"):format(rev.dependencies[mod]), {
        "Add it to your plugin manager's spec, next to rev.",
      })
    end
  end

  local tool = rev.config.tool
  if vim.fn.executable(tool) == 1 then
    ok(("AI tool '%s' found on PATH"):format(tool))
  else
    warn(("AI tool '%s' not found on PATH"):format(tool), {
      ":RevToggle needs it. Install it or set `tool` in setup().",
    })
  end

  if rev.config.theme == nil then
    ok("Comment colors follow the active colorscheme")
  elseif rev.themes[rev.config.theme] then
    ok(("Theme '%s' is available"):format(rev.config.theme))
  else
    local names = vim.tbl_keys(rev.themes)
    table.sort(names)
    err(("Unknown theme '%s'"):format(rev.config.theme), {
      "Available themes: " .. table.concat(names, ", "),
    })
  end
end

return M
