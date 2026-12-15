--------------------------------------------------------treesitter
local api = vim.api
local group = api.nvim_create_augroup("treesitter", {})
local ts = require("nvim-treesitter")

------------------------------------------------------surge_parser
api.nvim_create_autocmd("User", {
	group = group,
	pattern = "TSUpdate",
	callback = function()
		require("nvim-treesitter.parsers").surge = {
			install_info = {
				url = "https://github.com/gholts/tree-sitter-surge",
				revision = "5b790485f5336abdca3f73bb8431143d7fa49678",
				queries = "queries",
				generate = true,
				generate_from_json = false,
			},
		}
	end,
})

-- One parser for every Surge filetype
vim.treesitter.language.register("surge", { "surge", "surge.module", "surge.ruleset" })

---------------------------------------------------install_parsers
if vim.fn.executable("tree-sitter") == 1 then
	ts.install({
		"astro",
		"bash",
		"css",
		"html",
		"javascript",
		"json",
		"lua",
		"python",
		"regex",
		"surge",
		"swift",
		"tsx",
		"typescript",
		"vimdoc",
		"yaml",
	})
	ts.update()
end

-----------------------------------------------enable_highlighting
api.nvim_create_autocmd("FileType", {
	group = group,
	pattern = {
		"help",
		"regex",
		"javascript",
		"typescript",
		"typescriptreact",
		"python",
		"lua",
		"json",
		"bash",
		"sh",
		"css",
		"html",
		"astro",
		"swift",
		"yaml",
		"surge",
		"surge.module",
		"surge.ruleset",
	},
	callback = function(ev)
		pcall(vim.treesitter.start, ev.buf)
	end,
})
