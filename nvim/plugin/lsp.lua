-------------------------------------------------------------mason
require("mason").setup({
	ui = {
		backdrop = 100,
		height = 0.8,
		icons = { package_installed = "✓", package_pending = "➜", package_uninstalled = "✗" },
	},
})

---------------------------------------------------------------lsp
-- Settings of each server live in lsp/ and after/lsp/
vim.lsp.config("*", { capabilities = require("cmp_nvim_lsp").default_capabilities() })
require("mason-lspconfig").setup({
	-- Most servers are installed with npm
	ensure_installed = vim.fn.executable("npm") == 1 and {
		"astro",
		"docker_language_server",
		"html",
		"jsonls",
		"lua_ls",
		"ruff",
		"tailwindcss",
		"ts_ls",
		"yamlls",
	} or {},
})
vim.lsp.enable("surge") -- installed with Surge.app, outside Mason
