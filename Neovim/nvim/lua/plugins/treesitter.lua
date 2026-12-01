-- nvim-treesitter "main" branch: parsers are installed with install() and
-- highlighting/indent are enabled per buffer (there is no configs.setup anymore).
local ts = require('nvim-treesitter')

-- Parsers that were installed with the old config
ts.install({
  'bash', 'c', 'css', 'desktop', 'dockerfile', 'gitignore', 'html', 'javascript',
  'json', 'lua', 'markdown', 'markdown_inline', 'python', 'toml', 'typescript', 'vimdoc', 'xml', 'yaml',
})

vim.api.nvim_create_autocmd('FileType', {
  callback = function(args)
    local lang = vim.treesitter.language.get_lang(args.match)
    if not lang then return end

    -- auto_install: install the parser the first time a filetype is opened
    if not vim.list_contains(ts.get_installed(), lang) then
      if vim.list_contains(ts.get_available(), lang) then
        ts.install(lang):await(vim.schedule_wrap(function()
          if vim.api.nvim_buf_is_valid(args.buf) then
            pcall(vim.treesitter.start, args.buf, lang)
          end
        end))
      end
      return
    end

    if pcall(vim.treesitter.start, args.buf, lang) then
      vim.bo[args.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
})

-- Folding by indent, everything open by default
vim.opt.foldlevel = 99
vim.opt.foldmethod = "indent"
