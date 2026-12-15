------------------------------------------------------------------
--     █████████  █████               ████   █████
--    ███░░░░░███░░███               ░░███  ░░███
--   ███     ░░░  ░███████    ██████  ░███  ███████    █████
--  ░███          ░███░░███  ███░░███ ░███ ░░░███░    ███░░
--  ░███    █████ ░███ ░███ ░███ ░███ ░███   ░███    ░░█████
--  ░░███  ░░███  ░███ ░███ ░███ ░███ ░███   ░███ ███ ░░░░███
--   ░░█████████  ████ █████░░██████  █████  ░░█████  ██████
--    ░░░░░░░░░  ░░░░ ░░░░░  ░░░░░░  ░░░░░    ░░░░░  ░░░░░░
------------------------------------------------------------------
vim.loader.enable()

--------------------------------------------------------------core
require("options")
require("keymaps")

-----------------------------------------------------------plugins
vim.pack.add(vim.tbl_map(function(repo)
	return "https://github.com/" .. repo
end, {
	-- Colors
	"nyoom-engineering/oxocarbon.nvim",
	"f-person/auto-dark-mode.nvim",
	-- Syntax, LSP & Formatting
	"nvim-treesitter/nvim-treesitter",
	"neovim/nvim-lspconfig",
	"mason-org/mason.nvim",
	"mason-org/mason-lspconfig.nvim",
	"stevearc/conform.nvim",
	-- Completion
	"hrsh7th/nvim-cmp",
	"hrsh7th/cmp-nvim-lsp",
	"hrsh7th/cmp-buffer",
	"hrsh7th/cmp-path",
	"hrsh7th/cmp-cmdline",
	"js-everts/cmp-tailwind-colors",
	-- Files, Search & Buffers
	"stevearc/oil.nvim",
	"malewicz1337/oil-git.nvim",
	"ibhagwan/fzf-lua",
	"nvim-mini/mini.nvim",
	"serhez/bento.nvim",
	-- Editing
	"chrishrb/gx.nvim",
	"abecodes/tabout.nvim",
	"chaoren/vim-wordmotion",
	"sphamba/smear-cursor.nvim",
	"mbbill/undotree",
}))

-----------------------------------------------------after_plugins
require("theme")
require("autocmds")
