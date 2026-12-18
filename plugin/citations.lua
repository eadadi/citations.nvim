if vim.g.loaded_citations_nvim then return end
vim.g.loaded_citations_nvim = true

require("citations").setup()
