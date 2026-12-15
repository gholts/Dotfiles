---------------------------------------------------------------fzf
local fzf = require("fzf-lua")
local preview = vim.fs.joinpath(vim.env.XDG_CONFIG_HOME or vim.fn.expand("~/.config"), "bin/fzf/preview")

fzf.setup({
	winopts = {
		split = "belowright new",
		preview = {
			-- Same preview script as fzf in the shell
			default = vim.fn.executable(preview) == 1 and "bat_native" or "builtin",
			border = "single",
			vertical = "down:50%",
			horizontal = "right:60%",
			flip_columns = 100,
			title = false,
		},
	},
	-- Keep fzf-lua's path parsing, line highlighting, and scroll positioning.
	previewers = { bat_native = { cmd = vim.fn.shellescape(preview), args = "" } },
	-- Unsaved and terminal buffers need Neovim's buffer previewer.
	buffers = { previewer = "builtin" },
})

-- Use fzf for vim.ui.select
if vim.fn.executable("fzf") == 1 then
	fzf.register_ui_select()
end

-----------------------------------------------------image_preview
-- Neovim consumes APC packets; forward only silent graphics from fzf buffers.
vim.api.nvim_create_autocmd("TermRequest", {
	group = vim.api.nvim_create_augroup("fzf_graphics", {}),
	callback = function(ev)
		local control = ev.data.sequence:match("^\027_G([^;]*);")
		if vim.bo[ev.buf].filetype == "fzf" and control and ("," .. control .. ","):find(",q=2,", 1, true) then
			vim.api.nvim_ui_send(ev.data.sequence .. ev.data.terminator)
		end
	end,
})
