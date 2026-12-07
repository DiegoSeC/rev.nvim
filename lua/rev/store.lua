-- Persists review comments outside the project, one JSON file per git repository:
--   stdpath("data")/rev/<sha256 of git root>.json
-- Nothing is written into the repository itself.
local M = {}

local function dir()
  return vim.fn.stdpath("data") .. "/rev"
end

---@param git_root string
---@return string
function M.file_for(git_root)
  return dir() .. "/" .. vim.fn.sha256(git_root) .. ".json"
end

--- Loads all comments for a repository.
---@param git_root string
---@return table[]|nil comments, string|nil err
function M.load(git_root)
  local path = M.file_for(git_root)
  if vim.fn.filereadable(path) == 0 then
    return {}
  end
  local ok, data = pcall(vim.fn.json_decode, table.concat(vim.fn.readfile(path), "\n"))
  if not ok or type(data) ~= "table" or type(data.comments) ~= "table" then
    -- Refuse to continue rather than overwrite a file we cannot read.
    return nil, "corrupt comment file: " .. path
  end
  return data.comments
end

--- Writes all comments of a repository.
---@param git_root string
---@param comments table[]
---@return boolean ok, string|nil err
local function write(git_root, comments)
  vim.fn.mkdir(dir(), "p")
  local payload = vim.fn.json_encode({ git_root = git_root, comments = comments })
  if vim.fn.writefile({ payload }, M.file_for(git_root)) ~= 0 then
    return false, "could not write " .. M.file_for(git_root)
  end
  return true
end

--- Appends a comment for a repository.
---@param git_root string
---@param comment table
---@return boolean ok, string|nil err
function M.append(git_root, comment)
  local comments, err = M.load(git_root)
  if not comments then
    return false, err
  end
  table.insert(comments, comment)
  return write(git_root, comments)
end

--- Removes the comment with the given id from a repository.
---@param git_root string
---@param id string
---@return boolean ok, string|nil err
function M.remove(git_root, id)
  local comments, err = M.load(git_root)
  if not comments then
    return false, err
  end
  local kept, found = {}, false
  for _, c in ipairs(comments) do
    if c.id == id then
      found = true
    else
      table.insert(kept, c)
    end
  end
  if not found then
    return false, "comment not found"
  end
  return write(git_root, kept)
end

--- Loads the comments that are still open (not completed) for a repository.
---@param git_root string
---@return table[]|nil comments, string|nil err
function M.load_open(git_root)
  local comments, err = M.load(git_root)
  if not comments then
    return nil, err
  end
  local open = {}
  for _, c in ipairs(comments) do
    if c.status ~= "completed" then
      table.insert(open, c)
    end
  end
  return open
end

--- Marks a comment as completed (hidden from lists, removed by the next cleanup).
---@param git_root string
---@param id string
---@return boolean ok, string|nil err
function M.set_status(git_root, id)
  local comments, err = M.load(git_root)
  if not comments then
    return false, err
  end
  local found = false
  for _, c in ipairs(comments) do
    if c.id == id then
      found = true
      c.status = "completed"
      c.completed_at = os.date("!%Y-%m-%dT%H:%M:%SZ")
    end
  end
  if not found then
    return false, "comment not found"
  end
  return write(git_root, comments)
end

--- Cleanup: deletes every completed comment of a repository.
---@param git_root string
---@return integer removed number of comments deleted (0 on error)
function M.purge_completed(git_root)
  local comments = M.load(git_root)
  if not comments then
    return 0
  end
  local kept = {}
  for _, c in ipairs(comments) do
    if c.status ~= "completed" then
      table.insert(kept, c)
    end
  end
  local removed = #comments - #kept
  if removed == 0 or not write(git_root, kept) then
    return 0
  end
  return removed
end

--- Whether the last commit (HEAD) covers a comment's lines, so the comment can be removed.
--- Modified side: the saved snapshot is in the committed file, so the change was committed.
--- Original side: the saved snapshot is gone from the committed file, so the deletion was committed.
--- A commit that only took part of the change leaves the comment in place.
---@param git_root string
---@param c table
---@return boolean
local function covered_by_commit(git_root, c)
  if type(c.path) ~= "string" or type(c.snapshot) ~= "string" or c.snapshot == "" then
    return false
  end
  local out = vim.fn.systemlist({ "git", "-C", git_root, "show", "HEAD:" .. c.path })
  if vim.v.shell_error ~= 0 then
    -- No commit yet, or the file is not in HEAD: nothing can be confirmed, so keep the comment.
    return false
  end
  -- Compare without carriage returns: a CRLF working copy must still match an LF snapshot and vice versa.
  local committed = table.concat(out, "\n"):gsub("\r", "")
  local snapshot = c.snapshot:gsub("\r", "")
  local found = string.find(committed, snapshot, 1, true) ~= nil
  if c.side == "original" then
    return not found
  end
  return found
end

--- Cleanup: deletes every comment whose lines the last commit covers (see covered_by_commit).
---@param git_root string
---@return integer removed number of comments deleted (0 on error)
function M.purge_committed(git_root)
  local comments = M.load(git_root)
  if not comments then
    return 0
  end
  local kept, removed = {}, 0
  for _, c in ipairs(comments) do
    if covered_by_commit(git_root, c) then
      removed = removed + 1
    else
      table.insert(kept, c)
    end
  end
  if removed == 0 or not write(git_root, kept) then
    return 0
  end
  return removed
end

return M
