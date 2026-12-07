-- :RevComment — add a review comment on the line under the cursor in a CodeDiff view.
local store = require("rev.store")

local M = {}

local function notify(msg, level)
  vim.notify("rev: " .. msg, level or vim.log.levels.WARN)
end

--- Works out what the cursor or selection is pointing at inside a CodeDiff session.
---@param line1 integer first line (1-based)
---@param line2 integer last line (1-based, inclusive)
---@return table|nil anchor, string|nil reason
function M.anchor(line1, line2)
  local ok, codediff = pcall(require, "codediff.api")
  if not ok then
    return nil, "codediff.nvim is not installed"
  end

  local sess = codediff.get_session()
  if not sess then
    return nil, "only works inside a CodeDiff view (run :CodeDiff first)"
  end

  local win = vim.api.nvim_get_current_win()
  local pane, side
  if win == sess.modified.winid then
    pane, side = sess.modified, "modified"
  elseif win == sess.original.winid then
    pane, side = sess.original, "original"
  else
    return nil, "move the cursor into a diff pane, not the explorer"
  end

  if not pane.path or not sess.git_root then
    return nil, "this pane has no file to comment on"
  end

  local start_line, end_line = math.min(line1, line2), math.max(line1, line2)
  -- Copy of the commented lines, so a later edit that changes them can be detected.
  local count = vim.api.nvim_buf_line_count(pane.bufnr)
  local lines = vim.api.nvim_buf_get_lines(pane.bufnr, start_line - 1, math.min(end_line, count), false)

  return {
    git_root = sess.git_root,
    path = pane.path,
    revision = pane.revision or "WORKING",
    side = side,
    start_line = start_line,
    end_line = end_line,
    snapshot = table.concat(lines, "\n"),
  }
end

--- Formats the line or range for display, e.g. "12" or "12-18".
---@param anchor table
---@return string
local function lines_label(anchor)
  if anchor.start_line == anchor.end_line then
    return tostring(anchor.start_line)
  end
  return ("%d-%d"):format(anchor.start_line, anchor.end_line)
end

--- Footer with the modal's actions, each shown as a button: [icon key].
--- Icons are Nerd Font codicons: U+EB4B (cod-save) and U+EA76 (cod-close).
---@return table[] chunks
function M.footer()
  local sep = { " ", "SnacksFooter" }
  local function button(icon, lhs)
    return { ("[ %s %s ]"):format(vim.fn.nr2char(icon), lhs), "SnacksFooterKey" }
  end
  return {
    sep,
    button(0xEB4B, "<C-s>"),
    sep,
    button(0xEA76, "q"),
    sep,
  }
end

--- Opens the comment modal for the cursor line or the selected range.
--- With `fullscreen`, the modal takes the whole editor for longer comments.
---@param opts? { fullscreen?: boolean, line1?: integer, line2?: integer }
function M.open(opts)
  opts = opts or {}
  local cursor = vim.api.nvim_win_get_cursor(0)[1]
  local line1 = opts.line1 or cursor
  local line2 = opts.line2 or cursor

  -- Capture the anchor before the modal takes focus.
  local anchor, reason = M.anchor(line1, line2)
  if not anchor then
    notify(reason)
    return
  end

  local ok, Win = pcall(require, "snacks.win")
  if not ok then
    notify("snacks.nvim is required for the comment window", vim.log.levels.ERROR)
    return
  end

  local function save(self)
    local text = vim.trim(table.concat(vim.api.nvim_buf_get_lines(self.buf, 0, -1, false), "\n"))
    if text == "" then
      notify("comment is empty, nothing saved")
      return
    end

    local comment = {
      id = tostring(vim.uv.hrtime()),
      created = os.date("!%Y-%m-%dT%H:%M:%SZ"),
      path = anchor.path,
      revision = anchor.revision,
      side = anchor.side,
      start_line = anchor.start_line,
      end_line = anchor.end_line,
      snapshot = anchor.snapshot,
      text = text,
    }

    -- Cleanup: remove comments marked completed before adding the new one.
    local removed = store.purge_completed(anchor.git_root)

    local saved, err = store.append(anchor.git_root, comment)
    if not saved then
      notify(err, vim.log.levels.ERROR)
      return
    end

    self:close()
    require("rev.marks").refresh()
    require("rev.explorer").refresh()
    local cleaned = removed > 0 and (" (cleaned up %d completed)"):format(removed) or ""
    notify(("comment saved on %s:%s%s"):format(anchor.path, lines_label(anchor), cleaned), vim.log.levels.INFO)
  end

  local function cancel(self)
    self:close()
  end

  Win({
    position = "float",
    enter = true,
    width = opts.fullscreen and 0 or 70,
    height = opts.fullscreen and 0 or 10,
    border = "rounded",
    title = (" Comment on %s:%s (%s) "):format(anchor.path, lines_label(anchor), anchor.side),
    title_pos = "center",
    footer = M.footer(),
    footer_pos = "center",
    ft = "markdown",
    wo = { wrap = true, linebreak = true },
    keys = {
      ["<C-s>"] = { save, mode = { "n", "i" }, desc = "Save comment" },
      ["q"] = { cancel, mode = "n", desc = "Cancel" },
      ["<Esc>"] = { cancel, mode = "n", desc = "Cancel" },
    },
    on_buf = function(self)
      vim.cmd("startinsert")
    end,
  })
end

return M
