-- Virtual text markers for review comments, drawn in CodeDiff panes.
local store = require("rev.store")

local M = {}

M.ns = vim.api.nvim_create_namespace("rev_comments")
M.hl_group = "RevComment"
M.subtitle_hl_group = "RevCommentSubtitle"
-- Background of the lines a multi-line comment covers, so its range is visible.
M.range_hl_group = "RevCommentRange"
-- Nerd Font icon for multi-line comments (U+F07D, fa-arrows-v). Needs a Nerd Font in the terminal.
M.range_icon = vim.fn.nr2char(0xF07D)
M.outdated_text = "outdated: the code here changed after this comment was written"

--- Whether the lines a comment was written on no longer match the buffer.
--- Comments saved without a snapshot (before snapshots existed) are never outdated.
---@param c table
---@param bufnr integer|nil
---@return boolean
function M.is_outdated(c, bufnr)
  if c.snapshot == nil or not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  local count = vim.api.nvim_buf_line_count(bufnr)
  if c.start_line > count then
    return true
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, c.start_line - 1, math.min(c.end_line, count), false)
  return table.concat(lines, "\n") ~= c.snapshot
end

local function normalize_rev(rev)
  if rev == nil or rev == "" then
    return "WORKING"
  end
  return rev
end

--- Splits text into lines no wider than `width` display cells, breaking on spaces.
--- Words longer than `width` are split by character.
---@param text string
---@param width integer
---@return string[]
local function wrap(text, width)
  local out = {}
  for paragraph in (text .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for word in paragraph:gmatch("%S+") do
      while vim.fn.strdisplaywidth(word) > width do
        local head = vim.fn.strcharpart(word, 0, width)
        if line ~= "" then
          table.insert(out, line)
          line = ""
        end
        table.insert(out, head)
        word = vim.fn.strcharpart(word, vim.fn.strchars(head))
      end
      if line == "" then
        line = word
      elseif vim.fn.strdisplaywidth(line .. " " .. word) <= width then
        line = line .. " " .. word
      else
        table.insert(out, line)
        line = word
      end
    end
    table.insert(out, line)
  end
  return out
end

--- Builds the virtual lines shown below a line: every row gets a continuous
--- vertical bar on the left, so the comment reads as one block.
---@param list table[] comments starting on the same line, oldest first
---@param width integer usable display width
---@return table[] virt_lines
local function virt_lines_for(list, width)
  local rows = { {} } -- blank line above the block
  for _, c in ipairs(list) do
    if c.outdated then
      table.insert(rows, { { "  ▌ " .. M.outdated_text, M.subtitle_hl_group } })
    end
    if c.end_line > c.start_line then
      -- Small subtitle with the line range, only for multi-line comments.
      table.insert(rows, {
        { "  ▌ ", M.hl_group },
        { M.range_icon .. " " .. ("L%d-%d"):format(c.start_line, c.end_line), M.subtitle_hl_group },
      })
    end
    local lines = wrap(c.text, width - 4 - #"Rev: ")
    for i, line in ipairs(lines) do
      local label = i == 1 and "Rev: " or "     "
      table.insert(rows, { { "  ▌ " .. label .. line, M.hl_group } })
    end
  end
  table.insert(rows, {}) -- blank line below the block
  return rows
end

--- Defines the comment highlight: the text color only, no background.
--- Uses the configured theme's colors when there is one, otherwise the colorscheme's.
--- Re-created after each colorscheme change.
function M.define_highlight()
  -- Range background: the selection color, so it reads like a selection.
  vim.api.nvim_set_hl(0, M.range_hl_group, { link = "Visual" })
  local theme = require("rev").theme_colors()
  if theme then
    vim.api.nvim_set_hl(0, M.hl_group, { fg = theme.info })
    vim.api.nvim_set_hl(0, M.subtitle_hl_group, { fg = theme.comment })
    return
  end
  local info = vim.api.nvim_get_hl(0, { name = "DiagnosticVirtualTextInfo", link = false })
  vim.api.nvim_set_hl(0, M.hl_group, { fg = info.fg })
  -- Subtitle: dimmer than the comment text.
  local comment = vim.api.nvim_get_hl(0, { name = "Comment", link = false })
  vim.api.nvim_set_hl(0, M.subtitle_hl_group, { fg = comment.fg })
end

--- Usable text width for a buffer: the width of the window showing it, minus a margin.
---@param bufnr integer
---@return integer
local function width_for(bufnr)
  local win = vim.fn.bufwinid(bufnr)
  if win <= 0 then
    return 80
  end
  -- Window width minus the number/sign columns, keeping one cell free so the block never wraps.
  local textoff = vim.fn.getwininfo(win)[1].textoff
  return math.max(1, vim.api.nvim_win_get_width(win) - textoff - 1)
end

--- Draws the comments that belong to one pane, replacing earlier markers.
---@param bufnr integer|nil
---@param comments table[]
---@param side "modified"|"original"
---@param path string|nil
---@param revision string|nil
local function draw_pane(bufnr, comments, side, path, revision)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
    return
  end
  vim.api.nvim_buf_clear_namespace(bufnr, M.ns, 0, -1)
  if not path then
    return
  end

  -- Group matching comments by the line they start on.
  local by_line, rows, ranges = {}, {}, {}
  for _, c in ipairs(comments) do
    if c.side == side and c.path == path and normalize_rev(c.revision) == normalize_rev(revision) then
      local row = c.start_line - 1
      if not by_line[row] then
        by_line[row] = {}
        table.insert(rows, row)
      end
      table.insert(by_line[row], c)
      if c.end_line > c.start_line then
        table.insert(ranges, c)
      end
    end
  end

  local line_count = vim.api.nvim_buf_line_count(bufnr)
  -- Background on every line a multi-line comment covers (lines past the end are skipped).
  for _, c in ipairs(ranges) do
    for row = c.start_line - 1, math.min(c.end_line, line_count) - 1 do
      pcall(vim.api.nvim_buf_set_extmark, bufnr, M.ns, row, 0, {
        line_hl_group = M.range_hl_group,
        hl_eol = true,
      })
    end
  end
  local width = width_for(bufnr)
  for _, row in ipairs(rows) do
    table.sort(by_line[row], function(a, b)
      return a.created < b.created
    end)
    for _, c in ipairs(by_line[row]) do
      c.outdated = M.is_outdated(c, bufnr)
    end
    -- A comment whose line is past the end of the file is drawn on the last line, marked outdated.
    pcall(vim.api.nvim_buf_set_extmark, bufnr, M.ns, math.min(row, line_count - 1), 0, {
      virt_lines = virt_lines_for(by_line[row], width),
    })
  end
end

--- Redraws the comment markers for the CodeDiff session on a tabpage.
---@param tabpage? integer defaults to the current tabpage
function M.refresh(tabpage)
  local ok, codediff = pcall(require, "codediff.api")
  if not ok then
    return
  end
  local sess = codediff.get_session(tabpage)
  if not sess then
    return
  end

  local comments = store.load_open(sess.git_root) or {}
  draw_pane(sess.modified.bufnr, comments, "modified", sess.modified.path, sess.modified.revision)
  draw_pane(sess.original.bufnr, comments, "original", sess.original.path, sess.original.revision)
end

return M
