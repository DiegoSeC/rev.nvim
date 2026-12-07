-- :RevDone — mark a review comment as completed. Completed comments are hidden from lists and
-- markers, and are deleted by the cleanup that runs when a new comment is added.
local store = require("rev.store")
local comment = require("rev.comment")
local delete = require("rev.delete")

local M = {}

--- Shows a message through snacks.nvim's notifier when it is installed, otherwise through
--- vim.notify (which prints in the message area). Errors use the same path.
---@param msg string
---@param level? integer vim.log.levels value
local function notify(msg, level)
  level = level or vim.log.levels.INFO
  local ok, snacks = pcall(require, "snacks")
  if ok and type(snacks) == "table" and snacks.notifier and snacks.notifier.notify then
    snacks.notifier.notify("rev: " .. msg, level, { title = "rev" })
    return
  end
  vim.notify("rev: " .. msg, level)
end

--- Counts completed and total comments of a repository.
---@param git_root string
---@return integer|nil done, integer|nil total
local function progress(git_root)
  local comments = store.load(git_root)
  if not comments then
    return nil, nil
  end
  local done = 0
  for _, c in ipairs(comments) do
    if c.status == "completed" then
      done = done + 1
    end
  end
  return done, #comments
end

--- Success message for a completed comment, with the overall progress of the repository.
---@param git_root string
---@param what string description of the comment that was completed
local function report_done(git_root, what)
  local msg = "completed " .. what
  local done, total = progress(git_root)
  if done and total and total > 0 then
    msg = msg .. (" — %d of %d comments implemented"):format(done, total)
    if done == total then
      msg = msg .. ", all done"
    end
  end
  notify(msg)
end

--- Repository root of the current working directory, or nil.
---@return string|nil
local function repo_root()
  local out = vim.fn.systemlist({ "git", "rev-parse", "--show-toplevel" })
  if vim.v.shell_error == 0 and out[1] then
    return out[1]
  end
  return nil
end

--- Marks one comment as completed and redraws the places that show comments.
---@param git_root string
---@param c table
local function complete(git_root, c)
  local ok, err = store.set_status(git_root, c.id)
  if not ok then
    notify(err, vim.log.levels.ERROR)
    return
  end
  require("rev.marks").refresh()
  require("rev.explorer").refresh()
  report_done(git_root, ("comment on %s:%d"):format(c.path, c.start_line))
end

--- With an id (used by the AI tool, run headless from the repository), completes that comment.
--- Without one, completes the open comment(s) on the cursor line in a CodeDiff view.
---@param id? string
function M.run(id)
  if id and id ~= "" then
    local root = repo_root()
    if not root then
      notify("not inside a git repository", vim.log.levels.WARN)
      return
    end
    local ok, err = store.set_status(root, id)
    if not ok then
      notify(err, vim.log.levels.ERROR)
      return
    end
    report_done(root, "comment " .. id)
    return
  end

  local line = vim.api.nvim_win_get_cursor(0)[1]
  local anchor, reason = comment.anchor(line, line)
  if not anchor then
    notify(reason, vim.log.levels.WARN)
    return
  end

  local comments, err = store.load_open(anchor.git_root)
  if not comments then
    notify(err, vim.log.levels.ERROR)
    return
  end

  local found = delete.matches_on_line(comments, anchor, line)
  if #found == 0 then
    notify(("no open comment on line %d of %s"):format(line, anchor.path), vim.log.levels.WARN)
    return
  end
  if #found == 1 then
    complete(anchor.git_root, found[1])
    return
  end

  vim.ui.select(found, {
    prompt = "Complete which comment?",
    format_item = function(c)
      local text = c.text:match("[^\n]*") or ""
      return ("%s:%d  %s"):format(c.path, c.start_line, text)
    end,
  }, function(choice)
    if choice then
      complete(anchor.git_root, choice)
    end
  end)
end

return M
