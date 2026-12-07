# rev

Write review comments on lines of a [codediff.nvim](https://github.com/esmuellert/codediff.nvim) diff, then send them all to an AI coding tool.

## Requirements

- Neovim 0.9+
- [snacks.nvim](https://github.com/folke/snacks.nvim)
- [codediff.nvim](https://github.com/esmuellert/codediff.nvim)

## Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "DiegoSeC/rev.nvim",
  dependencies = { "folke/snacks.nvim", "esmuellert/codediff.nvim" },
  opts = {},
}
```

Other managers:

```lua
-- mini.deps
MiniDeps.add({
  source = "DiegoSeC/rev.nvim",
  depends = { "folke/snacks.nvim", "esmuellert/codediff.nvim" },
})
require("rev").setup({})

-- packer.nvim
use {
  "DiegoSeC/rev.nvim",
  requires = { "folke/snacks.nvim", "esmuellert/codediff.nvim" },
  config = function() require("rev").setup({}) end,
}
```

```vim
" vim-plug
Plug 'folke/snacks.nvim'
Plug 'esmuellert/codediff.nvim'
Plug 'DiegoSeC/rev.nvim'
lua require("rev").setup({})
```

Run `:checkhealth rev` to confirm the setup, and `:help rev` for the full reference.

## Configuration

All options are optional:

```lua
opts = {
  tool = "claude", -- command started by :RevToggle, e.g. "opencode"
  theme = nil,     -- nil follows your colorscheme; "catppuccin" uses Catppuccin Mocha colors
}
```

## Usage

Open a diff with `:CodeDiff`, move the cursor onto a line in either pane, then:

| Command | What it does |
| --- | --- |
| `:RevComment` | Write a comment on the current line or selected lines. `<C-s>` saves, `q` or `<Esc>` cancels. |
| `:RevComment!` | Same, in a fullscreen window. |
| `:RevDelete` | Delete the comment under the cursor. Asks which one if several cover the line. |
| `:RevDone [id]` | Mark the comment on the current line, or the given id, as completed. |
| `:RevPush` | Copy a prompt with all the repository's comments to the clipboard, ready to paste into an AI tool. |
| `:RevToggle` | Open the AI tool in a fullscreen terminal, or hide it. The session keeps running while hidden. |

Comments are saved under Neovim's data directory (`stdpath("data")/rev/`), one file per repository. Your project is not changed.

The CodeDiff explorer has a **Comments** section listing every comment; press `<CR>` on one to jump to it.

## Development

Test in an isolated Neovim, without your own config:

```sh
nvim --clean -u dev/init.lua
```

Plugins install into `.dev/`, which is git-ignored. Delete it to reset.

The Comments section wraps some codediff.nvim internals, written for v4.2.2. Check it after updating codediff.nvim.
