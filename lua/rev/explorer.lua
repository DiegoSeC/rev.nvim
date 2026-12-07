-- "Comments" section in the CodeDiff explorer tree.
--
-- Lists the saved review comments of the repository. Each row shows an icon
-- (single or multi-line), the file path (cut at the start with "…" when it is
-- too long), and the line or range. <CR> opens the file in CodeDiff at the
-- comment's line.
--
-- codediff.nvim has no extension point for the explorer, so this wraps a few of
-- its functions (tree data, row formatting, explorer creation). It was written
-- against codediff.nvim v4.2.2; if an update changes those functions, this
-- module is the place to adjust.
local store = require("rev.store")
local marks = require("rev.marks")

local M = {}

M.group_name = "comments"
-- Nerd Font icon for single-line comments (U+F075, fa-comment).
-- Multi-line comments use marks.range_icon, the same icon as the inline markers.
M.single_icon = vim.fn.nr2char(0xF075)

local installed = false

local function width(text)
  return vim.fn.strdisplaywidth(text)
end

local function explorer_config()
  local ok, config = pcall(require, "codediff.config")
  return ok and config.options.explorer or {}
end

local function ellipsis()
  local value = explorer_config().ellipsis
  if value == nil then
    return "…"
  end
  return value
end

--- Keeps the end of a path. If it is wider than `max`, the start is replaced by an ellipsis.
---@param path string
---@param max integer display width available
---@return string
local function fit_path(path, max)
  if width(path) <= max then
    return path
  end
  local ell = ellipsis()
  local budget = max - width(ell)
  local chars = vim.fn.split(path, "\\zs")
  local kept, used = {}, 0
  for i = #chars, 1, -1 do
    local w = width(chars[i])
    if used + w > budget then
      break
    end
    table.insert(kept, 1, chars[i])
    used = used + w
  end
  return ell .. table.concat(kept)
end

--- "12" for one line, "12-18" for a range, with " outdated" when the code changed since the comment.
---@param c table
---@return string
local function line_label(c)
  local label = tostring(c.start_line)
  if c.end_line > c.start_line then
    label = ("%d-%d"):format(c.start_line, c.end_line)
  end
  if c.outdated then
    label = label .. " outdated"
  end
  return label
end

--- Buffer of the CodeDiff pane a comment is drawn in, or nil when its file is not open in the session.
---@param sess table|nil
---@param c table
---@return integer|nil
local function pane_bufnr(sess, c)
  if not sess then
    return nil
  end
  local pane = c.side == "original" and sess.original or sess.modified
  if pane.path ~= c.path or (pane.revision or "WORKING") ~= (c.revision or "WORKING") then
    return nil
  end
  return pane.bufnr
end

--- Finds the explorer group a path belongs to, mirroring codediff's own order.
---@param status_result table
---@param path string
---@return string group, table|nil entry
local function find_entry(status_result, path)
  for _, group in ipairs({ "conflicts", "unstaged", "staged" }) do
    for _, entry in ipairs(status_result[group] or {}) do
      if entry.path == path then
        return group, entry
      end
    end
  end
  return "unstaged", nil
end

--- Row for one comment: [indent][icon] path ........ line.
---@param node table
---@param max_width integer
---@return table line
local function prepare_comment(node, max_width)
  local data = node.data
  local c = data.comment
  local icon = c.end_line > c.start_line and marks.range_icon or M.single_icon
  local indent = string.rep("  ", node:get_depth() - 1)
  local label = line_label(c)

  -- Fit the path into what is left after the prefix, the line label and a gap.
  local prefix_width = width(indent) + width(icon) + 1
  local budget = math.max(1, max_width - prefix_width - width(label) - 2)
  local path = fit_path(c.path, budget)

  local layout = {
    left = {
      {
        segments = {
          { text = indent, hl = "Normal" },
          { text = icon, hl = marks.hl_group },
          { text = " ", hl = "Normal" },
        },
      },
      { segments = { { text = path, hl = "Normal" } } },
    },
    right = {
      { segments = { { text = label, hl = marks.subtitle_hl_group } } },
    },
    min_gap = 1,
  }
  return require("codediff.ui.explorer.line_layout").render(layout, max_width, nil, ellipsis())
end

--- Builds the "Comments (N)" group node, or nil when there are no comments.
---@param git_root string
---@param status_result table
---@return table|nil
local function build_section(git_root, status_result)
  local comments = store.load_open(git_root)
  if not comments or #comments == 0 then
    return nil
  end

  local sorted = vim.deepcopy(comments)
  table.sort(sorted, function(a, b)
    if a.path ~= b.path then
      return a.path < b.path
    end
    return a.start_line < b.start_line
  end)

  local Tree = require("codediff.ui.lib.tree")
  local ok_api, codediff = pcall(require, "codediff.api")
  local sess = ok_api and codediff.get_session() or nil
  local children = {}
  for _, c in ipairs(sorted) do
    c.outdated = marks.is_outdated(c, pane_bufnr(sess, c))
    local group, entry = find_entry(status_result or {}, c.path)
    table.insert(
      children,
      Tree.Node({
        text = c.path,
        data = {
          type = "comment",
          comment = c,
          path = c.path,
          group = group,
          status = entry and entry.status or nil,
          old_path = entry and entry.old_path or nil,
          git_root = git_root,
        },
      })
    )
  end

  return Tree.Node({
    text = "Comments",
    data = {
      type = "group",
      name = M.group_name,
      label = "Comments",
      file_count = #sorted,
      files = {},
    },
  }, children)
end

--- Moves the cursor to a comment's line in one pane of the CodeDiff session.
---@param tabpage integer
---@param c table comment
local function jump_to(tabpage, c)
  local ok, codediff = pcall(require, "codediff.api")
  if not ok then
    return
  end
  local sess = codediff.get_session(tabpage)
  if not sess then
    return
  end
  -- Same side as the inline marker, so the cursor lands where the comment is drawn.
  local pane = c.side == "original" and sess.original or sess.modified
  if not pane.winid or not vim.api.nvim_win_is_valid(pane.winid) then
    return
  end
  local line = math.min(c.start_line, vim.api.nvim_buf_line_count(pane.bufnr))
  vim.api.nvim_set_current_win(pane.winid)
  vim.api.nvim_win_set_cursor(pane.winid, { math.max(1, line), 0 })
  vim.cmd("normal! zz")
end

--- Opens the file of a comment row in CodeDiff and jumps to the comment line.
---@param explorer table
---@param original fun(file: table, opts?: table): any codediff's own on_file_select
---@param row table comment row data
local function open_comment(explorer, original, row)
  local file = {
    path = row.path,
    group = row.group,
    status = row.status,
    old_path = row.old_path,
    git_root = row.git_root,
  }
  -- force: re-render even when the file is already selected, so the jump below always runs after a render.
  local ok = original(file, { force = true })
  if ok == false then
    vim.notify("rev: could not open " .. row.path, vim.log.levels.WARN)
    return
  end
  vim.api.nvim_create_autocmd("User", {
    pattern = "CodeDiffRender",
    callback = function(args)
      if not args.data or args.data.tabpage ~= explorer.tabpage then
        return
      end
      vim.schedule(function()
        jump_to(explorer.tabpage, row.comment)
      end)
      return true -- remove this autocmd
    end,
  })
end

--- Routes <CR> on a comment row to open_comment; other rows keep codediff's behaviour.
--- Also maps `d` on a comment row to delete that comment (after confirmation).
---@param explorer table
local function attach(explorer)
  if explorer.rev_attached then
    return
  end
  explorer.rev_attached = true
  local original = explorer.on_file_select
  explorer.on_file_select = function(file, opts)
    if file and file.type == "comment" then
      return open_comment(explorer, original, file)
    end
    return original(file, opts)
  end

  -- `d` is not bound in codediff's explorer by default. On other rows it does nothing.
  vim.keymap.set("n", "d", function()
    local node = explorer.tree and explorer.tree:get_node()
    if not node or not node.data or node.data.type ~= "comment" then
      return
    end
    require("rev.delete").confirm_delete(node.data.git_root, node.data.comment)
  end, { buffer = explorer.split.bufnr, nowait = true, silent = true, desc = "rev: delete comment" })
end

--- Redraws the explorer tree of a CodeDiff session so it shows the current comments.
---@param tabpage? integer defaults to the current tabpage
function M.refresh(tabpage)
  -- codediff.nvim is often lazy-loaded (cmd = "CodeDiff"), so install() at startup found nothing to hook.
  -- By the time a render event fires, codediff is loaded: hook it, then attach this explorer.
  M.install()
  local ok, lifecycle = pcall(require, "codediff.ui.lifecycle")
  if not ok then
    return
  end
  local explorer = lifecycle.get_panel_view(tabpage or vim.api.nvim_get_current_tabpage())
  -- Only the file explorer is ours to refresh; history panels have no status_result.
  if not explorer or not explorer.data or not explorer.data.status_result then
    return
  end
  attach(explorer)
  require("codediff.ui.explorer.tree").rebuild(explorer)
end

--- Wraps codediff's explorer functions. Safe to call more than once.
--- Does nothing when codediff.nvim is not installed.
function M.install()
  if installed then
    return
  end
  local ok_tree, tree_module = pcall(require, "codediff.ui.explorer.tree")
  local ok_nodes, nodes_module = pcall(require, "codediff.ui.explorer.nodes")
  local ok_explorer, explorer_module = pcall(require, "codediff.ui.explorer")
  if not (ok_tree and ok_nodes and ok_explorer) then
    return
  end
  installed = true

  local create_tree_data = tree_module.create_tree_data
  tree_module.create_tree_data = function(status_result, git_root, base_revision, is_dir_mode, visible_groups)
    local groups = create_tree_data(status_result, git_root, base_revision, is_dir_mode, visible_groups)
    -- Only the status views (not dir or revision compare) have a per-repository comment list.
    if is_dir_mode or base_revision or not git_root then
      return groups
    end
    local section = build_section(git_root, status_result)
    if section then
      table.insert(groups, section)
    end
    return groups
  end

  local prepare_node = nodes_module.prepare_node
  nodes_module.prepare_node = function(node, max_width, selected_path, selected_group)
    if node.data and node.data.type == "comment" then
      return prepare_comment(node, max_width)
    end
    return prepare_node(node, max_width, selected_path, selected_group)
  end

  local create = explorer_module.create
  explorer_module.create = function(data, tabpage, width_arg)
    local explorer = create(data, tabpage, width_arg)
    if explorer then
      attach(explorer)
    end
    return explorer
  end
end

return M
