------------------------------------------------------------lua_ls
return {
	settings = {
		Lua = {
			runtime = { version = "LuaJIT" },
			diagnostics = { globals = { "vim", "require" } },
			workspace = {
				-- Know Neovim's API and the installed plugins
				library = vim.api.nvim_get_runtime_file("", true),
				checkThirdParty = false,
			},
			format = { enable = false }, -- stylua does it
		},
	},
}
