-- :RevDelete — delete the review comment on the line under the cursor in a CodeDiff view.
local store = require("rev.store")
local comment = require("rev.comment")

local M = {}

local function notify(msg, level)
  vim.notify("rev: " .. msg, level or vim.log.levels.WARN)
end

local function normalize_rev(rev)
  if rev == nil or rev == "" then
    return "WORKING"
  end
  return rev
end

--- Short description of a comment for prompts: "path:12" or "path:12-18".
---@param c table
---@return string
local function describe(c)
  local lines = c.start_line == c.end_line and tostring(c.start_line) or ("%d-%d"):format(c.start_line, c.end_line)
  return ("%s:%s"):format(c.path, lines)
end

--- Comments that cover `line` in the pane described by `anchor`, the same pane the marker is drawn in.
---@param comments table[]
---@param anchor table
---@param line integer
---@return table[]
function M.matches_on_line(comments, anchor, line)
  local found = {}
  for _, c in ipairs(comments) do
    if
      c.path == anchor.path
      and c.side == anchor.side
      and normalize_rev(c.revision) == normalize_rev(anchor.revision)
      and c.start_line <= line
      and line <= c.end_line
    then
      table.insert(found, c)
    end
  end
  return found
end

--- Deletes one comment from the store and redraws the places that show comments.
---@param git_root string
---@param c table
local function remove(git_root, c)
  local ok, err = store.remove(git_root, c.id)
  if not ok then
    notify(err, vim.log.levels.ERROR)
    return
  end
  require("rev.marks").refresh()
  require("rev.explorer").refresh()
  notify("deleted comment on " .. describe(c), vim.log.levels.INFO)
end

--- Asks to confirm deleting one comment, then deletes it.
--- Used by :RevDelete and by the `d` key on a comment row in the CodeDiff explorer tree.
---@param git_root string
---@param c table
function M.confirm_delete(git_root, c)
  vim.ui.select({ "Delete", "Cancel" }, {
    prompt = "Delete comment on " .. describe(c) .. "?",
  }, function(choice)
    if choice == "Delete" then
      remove(git_root, c)
    end
  end)
end

--- Deletes the comment(s) covering the cursor line. Asks to confirm one comment, or to pick one of several.
function M.run()
  local line = vim.api.nvim_win_get_cursor(0)[1]

  -- Same anchor rules as :RevComment: must be inside a diff pane of a CodeDiff view.
  local anchor, reason = comment.anchor(line, line)
  if not anchor then
    notify(reason)
    return
  end

  local comments, err = store.load_open(anchor.git_root)
  if not comments then
    notify(err, vim.log.levels.ERROR)
    return
  end

  local found = M.matches_on_line(comments, anchor, line)
  if #found == 0 then
    notify(("no comment on line %d of %s"):format(line, anchor.path))
    return
  end

  if #found == 1 then
    M.confirm_delete(anchor.git_root, found[1])
    return
  end

  vim.ui.select(found, {
    prompt = "Delete which comment?",
    format_item = function(c)
      local text = c.text:match("[^\n]*") or ""
      return ("%s  %s"):format(describe(c), text)
    end,
  }, function(choice)
    if choice then
      remove(anchor.git_root, choice)
    end
  end)
end

return M
