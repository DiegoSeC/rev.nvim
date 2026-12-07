if vim.g.loaded_rev then
  return
end
vim.g.loaded_rev = true

-- Comment highlight, re-created after every colorscheme change.
require("rev.marks").define_highlight()
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    require("rev.marks").define_highlight()
  end,
})

-- Comments section in the CodeDiff explorer. Hooks codediff.nvim only if it is installed.
pcall(function()
  require("rev.explorer").install()
end)

-- Show saved comments in CodeDiff panes whenever codediff renders a view.
vim.api.nvim_create_autocmd("User", {
  pattern = "CodeDiffRender",
  callback = function(args)
    local tabpage = args.data and args.data.tabpage or nil
    require("rev.marks").refresh(tabpage)
    require("rev.explorer").refresh(tabpage)
  end,
})

vim.api.nvim_create_user_command("RevDelete", function()
  require("rev.delete").run()
end, {
  desc = "rev: delete the comment on the current line in a CodeDiff view",
})

vim.api.nvim_create_user_command("RevPush", function()
  require("rev.push").run()
end, {
  desc = "rev: send an AI prompt with all review comments to the AI tool (also copied to the clipboard)",
})

vim.api.nvim_create_user_command("RevToggle", function()
  require("rev.toggle").run()
end, {
  desc = "rev: open or hide the AI tool (config.tool) in a fullscreen terminal",
})

vim.api.nvim_create_user_command("RevDone", function(opts)
  require("rev.done").run(opts.args)
end, {
  nargs = "?",
  desc = "rev: mark the comment on the current line as completed (or the comment with the given id)",
})

vim.api.nvim_create_user_command("RevComment", function(opts)
  require("rev.comment").open({
    fullscreen = opts.bang,
    line1 = opts.line1,
    line2 = opts.line2,
  })
end, {
  bang = true,
  range = true,
  desc = "rev: comment on the current line or selected lines in a CodeDiff view (! for fullscreen)",
})
