---------------------------------------------------------------oil
require("oil").setup({
	win_options = { signcolumn = "auto" },
	float = { preview_split = "right" },
	view_options = {
		show_hidden = true,
		is_always_hidden = function(name)
			return name == ".DS_Store"
		end,
	},
})

-----------------------------------------------------------oil_git
require("oil-git").setup({ debounce_ms = 50, show_branch = true, branch_format = "[%s]" })

----------------------------------------------------confirm_window
-- <CR> accepts file changes, same as y
vim.api.nvim_create_autocmd("FileType", {
	group = vim.api.nvim_create_augroup("oil_preview", {}),
	pattern = "oil_preview",
	callback = function(ev)
		vim.keymap.set("n", "<CR>", "y", { buf = ev.buf, remap = true, nowait = true })
	end,
})

--------------------------------------------------------remote_ssh
-- Open the file list when connected without a file
if vim.v.startreason == "remote-ssh" then
	vim.api.nvim_create_autocmd("VimEnter", {
		nested = true,
		once = true,
		callback = function()
			if vim.fn.argc() == 0 then
				require("oil").open()
			end
		end,
	})
end
