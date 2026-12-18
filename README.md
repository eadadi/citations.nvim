# citations.nvim

Add and remove BibTeX references from LaTeX citations without leaving Neovim.

![Animated demo of adding a citation with Telescope](assets/add-citation.gif)

`citations.nvim` uses VimTeX to find and parse the bibliography files for the current project. With Telescope installed, `:AddCitation` opens a searchable picker with inclusion status, author and title in the result list, and the full BibTeX entry in the preview. The preview uses Neovim's built-in `bib` filetype highlighting, so your colorscheme controls its appearance. Without Telescope, it falls back to `vim.ui.select`.

Inside an existing citation, select a key and press Enter to add or remove it. Use Tab to mark multiple keys, then Enter to apply them together. Escape closes the picker. Outside a citation, the command inserts a new `\cite{...}` at the cursor. Keys stay in their existing order, one per line, with `%` after the final key.

## Installation

Using [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "eadadi/citations.nvim",
  dependencies = { "lervag/vimtex" },
}
```

Install [Telescope](https://github.com/nvim-telescope/telescope.nvim) separately for the richer picker shown above. VimTeX is required.

## Example

Open [`examples/main.tex`](examples/main.tex) in Neovim, place the cursor inside the citation, and run `:AddCitation`. The example bibliography is in [`examples/references.bib`](examples/references.bib).

## License

MIT
