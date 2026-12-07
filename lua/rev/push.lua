-- :RevPush — build an AI prompt from all review comments of the repository and copy it to the clipboard.
local store = require("rev.store")

local M = {}

-- Lines of code included per comment, so the AI sees what the comment is about without the whole file.
local MAX_SNIPPET_LINES = 40

local function notify(msg, level)
  vim.notify("rev: " .. msg, level or vim.log.levels.INFO)
end

local function normalize_rev(rev)
  if rev == nil or rev == "" then
    return "WORKING"
  end
  return rev
end

--- Repository root: the open CodeDiff session if there is one, otherwise the git root of the working directory.
---@return string|nil
local function git_root()
  local ok, codediff = pcall(require, "codediff.api")
  if ok then
    local sess = codediff.get_session()
    if sess and sess.git_root then
      return sess.git_root
    end
  end
  local out = vim.fn.systemlist({ "git", "rev-parse", "--show-toplevel" })
  if vim.v.shell_error == 0 and out[1] then
    return out[1]
  end
  return nil
end

--- Lines of the commented range from the working tree, or nil when they are not available.
---@param root string
---@param c table
---@return string[]|nil
local function snippet(root, c)
  if c.side == "original" then
    -- The original side is HEAD or the index, not the working tree: use the text saved with the comment.
    if not c.snapshot then
      return nil
    end
    local lines = vim.split(c.snapshot, "\n", { plain = true })
    return vim.list_slice(lines, 1, math.min(#lines, MAX_SNIPPET_LINES))
  end
  if normalize_rev(c.revision) ~= "WORKING" or c.side ~= "modified" then
    return nil
  end
  local ok, lines = pcall(vim.fn.readfile, root .. "/" .. c.path)
  if not ok then
    return nil
  end
  local out = {}
  for i = c.start_line, math.min(c.end_line, #lines, c.start_line + MAX_SNIPPET_LINES - 1) do
    table.insert(out, lines[i])
  end
  return out
end

--- Describes where a comment points, e.g. "lines 12-18 (modified, working tree)".
---@param c table
---@return string
local function location(c)
  local lines = c.start_line == c.end_line and ("line %d"):format(c.start_line) or ("lines %d-%d"):format(c.start_line, c.end_line)
  local where = c.side == "original" and "original side" or "modified side"
  local rev = normalize_rev(c.revision)
  if rev == "WORKING" then
    rev = "working tree"
  end
  return ("%s (%s, %s)"):format(lines, where, rev)
end

--- Builds the prompt text for a list of comments.
---@param root string
---@param comments table[]
---@return string
function M.build(root, comments)
  local sorted = vim.deepcopy(comments)
  table.sort(sorted, function(a, b)
    if a.path ~= b.path then
      return a.path < b.path
    end
    return a.start_line < b.start_line
  end)

  local out = {
    "I am reviewing changes in this repository. I left the comments below on the diff.",
    "",
    "Please:",
    "1. Read every comment and the code it refers to.",
    "2. Create a TODO list with one item per comment, numbered as below.",
    "3. Do each item, keeping the change to what the comment asks for.",
    "4. If a fix needs changes in a file that is not listed under \"Files with comments\", stop and ask me before editing it. Do not edit it without my approval.",
    "5. When finished, summarize what changed for each TODO item by its comment number, and mention anything you could not do.",
    ("Repository: %s"):format(root),
    ("Files with comments: %s"):format(table.concat(M.files(sorted), ", ")),
    "",
  }

  local current_path
  local index = 0
  for _, c in ipairs(sorted) do
    if c.path ~= current_path then
      current_path = c.path
      table.insert(out, ("## %s"):format(c.path))
      table.insert(out, "")
    end
    index = index + 1
    table.insert(out, ("### Comment %d: %s"):format(index, location(c)))
    local code = snippet(root, c)
    if code then
      table.insert(out, "Code:")
      table.insert(out, "```")
      vim.list_extend(out, code)
      table.insert(out, "```")
    end
    table.insert(out, "Comment:")
    for line in (c.text .. "\n"):gmatch("(.-)\n") do
      table.insert(out, "> " .. line)
    end
    table.insert(out, "")
  end

  return table.concat(out, "\n")
end

--- Unique file paths, in order.
---@param sorted table[]
---@return string[]
function M.files(sorted)
  local seen, files = {}, {}
  for _, c in ipairs(sorted) do
    if not seen[c.path] then
      seen[c.path] = true
      table.insert(files, c.path)
    end
  end
  return files
end

--- Copies text to the system clipboard, plus the unnamed register so `p` works without a provider.
---@param text string
---@return boolean ok
local function copy(text)
  vim.fn.setreg('"', text)
  local ok = pcall(vim.fn.setreg, "+", text)
  return ok
end

--- Creates the prompt for all comments of the current repository and copies it.
function M.run()
  local root = git_root()
  if not root then
    notify("not inside a git repository", vim.log.levels.WARN)
    return
  end

  local comments, err = store.load_open(root)
  if not comments then
    notify(err, vim.log.levels.ERROR)
    return
  end
  if #comments == 0 then
    notify("no comments to send", vim.log.levels.WARN)
    return
  end

  local text = M.build(root, comments)
  local copied = copy(text)
  local summary = ("prompt with %d comment(s) in %d file(s)"):format(#comments, #M.files(comments))

  -- Paste into the AI tool terminal; the clipboard copy stays as a fallback.
  if require("rev.toggle").send(text) then
    notify(summary .. " sent to the AI tool" .. (copied and ", also copied to the clipboard" or ""))
  elseif copied then
    notify(summary .. " copied to the clipboard")
  else
    notify("could not copy to the clipboard", vim.log.levels.ERROR)
  end
end

return M
