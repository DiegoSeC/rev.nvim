-- Isolated test config for rev. Does not read your own config.
--   nvim --clean -u dev/init.lua
--
-- Plugins are installed into <repo>/.dev/lazy, so nothing touches your
-- real Neovim data directory. Delete .dev/ to reset.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local dev = root .. "/.dev"
local lazypath = dev .. "/lazy.nvim"

if not vim.uv.fs_stat(lazypath) then
  vim.fn.system({
    "git", "clone", "--filter=blob:none", "--branch=stable",
    "https://github.com/folke/lazy.nvim.git", lazypath,
  })
end
vim.opt.rtp:prepend(lazypath)

require("lazy").setup({
  root = dev .. "/lazy",
  spec = {
    {
      dir = root,
      name = "rev",
      lazy = false,
      dependencies = { "folke/snacks.nvim", "esmuellert/codediff.nvim" },
      opts = {},
    },
  },
  install = { missing = true },
  change_detection = { enabled = false },
  performance = { reset_packpath = false, rtp = { reset = false } },
})
