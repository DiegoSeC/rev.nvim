local M = {}

local function notify(msg, level)
  vim.notify("rev: " .. msg, level or vim.log.levels.WARN)
end

--- Checks that the configured tool can be started.
---@return string|nil tool, table|nil snacks
local function resolve()
  local tool = require("rev").config.tool
  if type(tool) ~= "string" or tool == "" then
    notify("set `tool` in setup() to the command to run, e.g. \"claude\"")
    return nil
  end

  local ok, snacks = pcall(require, "snacks")
  if not ok or not snacks.terminal then
    notify("RevToggle needs snacks.nvim", vim.log.levels.ERROR)
    return nil
  end

  if vim.fn.executable(tool) ~= 1 then
    notify(("`%s` is not on your PATH"):format(tool), vim.log.levels.ERROR)
    return nil
  end

  return tool, snacks
end

--- Terminal options shared by RevToggle and RevPush, so both address the same terminal.
local function terminal_opts()
  -- One-cell padding on every side, painted with the terminal background (FloatBorder would show a frame color).
  local pad = { " ", "SnacksNormal" }
  return {
    -- width and height 0 mean the whole editor.
    win = { position = "float", width = 0, height = 0, border = { pad, pad, pad, pad, pad, pad, pad, pad } },
    interactive = true,
  }
end

--- Opens the configured AI tool in a fullscreen floating terminal, or hides it if it is already open.
--- The session stays alive between toggles, so reopening resumes the same conversation.
function M.run()
  local tool, snacks = resolve()
  if not tool then
    return
  end
  snacks.terminal.toggle(tool, terminal_opts())
end

--- Shows the AI tool (starting it if needed) and pastes `text` into it, then submits it.
---@param text string
---@return boolean ok
function M.send(text)
  local tool, snacks = resolve()
  if not tool then
    return false
  end

  local term = snacks.terminal.get(tool, terminal_opts())
  if not term or not term.buf or not vim.api.nvim_buf_is_valid(term.buf) then
    notify(("could not start `%s`"):format(tool), vim.log.levels.ERROR)
    return false
  end

  if not (term.win and vim.api.nvim_win_is_valid(term.win)) then
    term:show()
  end

  local job = vim.bo[term.buf].channel
  if not job or job == 0 then
    notify("the AI tool terminal is not running", vim.log.levels.ERROR)
    return false
  end

  -- Bracketed paste keeps newlines inside the prompt; the carriage return afterwards submits it.
  vim.api.nvim_chan_send(job, "\27[200~" .. text .. "\27[201~")
  vim.defer_fn(function()
    pcall(vim.api.nvim_chan_send, job, "\r")
  end, 100)
  return true
end

return M
