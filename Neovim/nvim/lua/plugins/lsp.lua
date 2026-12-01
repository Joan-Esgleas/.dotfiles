-- LSP with mason (native vim.lsp.config, Neovim 0.11+):
-- Completion capabilities from nvim-cmp for every server
vim.lsp.config('*', {
  capabilities = require('cmp_nvim_lsp').default_capabilities(),
})

require('mason').setup({})
-- mason-lspconfig v2 enables (vim.lsp.enable) every installed server automatically
require('mason-lspconfig').setup({
  ensure_installed = { 'clangd', 'html', 'lua_ls' },
})
