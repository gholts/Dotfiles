--------------------------------------------------------highlights
-- Applied again each time oxocarbon loads or the background changes
vim.api.nvim_create_autocmd("ColorScheme", {
	group = vim.api.nvim_create_augroup("theme", {}),
	pattern = "oxocarbon",
	callback = function()
		local c = require("oxocarbon").oxocarbon
		local hl = vim.api.nvim_set_hl

		-- Floating Windows
		hl(0, "FloatTitle", { fg = c.base05 })
		hl(0, "FloatFooter", { fg = c.base05 })
		hl(0, "FloatBorder", { fg = c.base03, bg = "NONE" })
		hl(0, "NormalFloat", { fg = c.base05, bg = c.base00 })

		-- Git Diff View
		local dark = vim.o.background == "dark"
		hl(0, "GitDiffAdd", { bg = dark and "#16291c" or "#ebf8ec" })
		hl(0, "GitDiffAddWord", { bg = dark and "#27592f" or "#b5e8b0" })
		hl(0, "GitDiffDelete", { bg = dark and "#331a1c" or "#fdeae8" })
		hl(0, "GitDiffDeleteWord", { bg = dark and "#70292d" or "#f5aca5" })
	end,
})

------------------------------------------follow_system_appearance
local function set(background)
	return function()
		if vim.g.colors_name ~= "oxocarbon" then
			vim.cmd.colorscheme("oxocarbon")
		end
		if vim.o.background ~= background then
			vim.o.background = background
		end
	end
end

require("auto-dark-mode").setup({
	update_interval = 1000,
	fallback = "dark",
	set_dark_mode = set("dark"),
	set_light_mode = set("light"),
})
