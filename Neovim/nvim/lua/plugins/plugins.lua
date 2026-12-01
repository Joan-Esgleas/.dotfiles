return {
  -- Telescope (fuzzy finder)
  {
    'nvim-telescope/telescope.nvim',
    version = '*', -- latest release
    dependencies = { 'nvim-lua/plenary.nvim' }
  },

  -- Treesitter (the old "master" branch is archived, "main" is the maintained one)
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate"
  },

  -- Mason (moved from williamboman/ to mason-org/)
  { "mason-org/mason.nvim" },
  { "mason-org/mason-lspconfig.nvim" },

  -- LSP (native vim.lsp.config, no lsp-zero needed since Neovim 0.11)
  { 'neovim/nvim-lspconfig' },
  -- Replaces folke/neodev.nvim (archived)
  {
    "folke/lazydev.nvim",
    ft = "lua",
    opts = {
      library = {
        { path = "${3rd}/luv/library", words = { "vim%.uv" } },
      },
    },
  },
  { 'nvimdev/lspsaga.nvim' },

  -- Complition
  { 'hrsh7th/cmp-nvim-lsp' },
  { 'hrsh7th/nvim-cmp' },
  { 'hrsh7th/cmp-buffer' },
  { 'hrsh7th/cmp-path' },

  --Diagnostics
  { 'nvimtools/none-ls.nvim' },
  { 'nvimtools/none-ls-extras.nvim' },

  -- UX
  {
    'nvim-lualine/lualine.nvim',
    dependencies = { 'nvim-tree/nvim-web-devicons' }
  },
  -- Moved from echasnovski/ to nvim-mini/
  { 'nvim-mini/mini.indentscope', version = false },
  { 'akinsho/bufferline.nvim',      version = "*",  dependencies = 'nvim-tree/nvim-web-devicons' },

  -- Snippets
  {
    "L3MON4D3/LuaSnip",
    build = "make install_jsregexp"
  },
  { "rafamadriz/friendly-snippets" },
  { 'saadparwaiz1/cmp_luasnip' },

  -- Themes
  { "catppuccin/nvim",             name = "catppuccin", priority = 1000 },
  { "ellisonleao/gruvbox.nvim" },

  {
    "kdheepak/lazygit.nvim",
    dependencies = {
      "nvim-lua/plenary.nvim",
    },
  }

}
