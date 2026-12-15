local api, fn = vim.api, vim.fn
local group = api.nvim_create_augroup("config", {})

--------------------------------------------------helper_functions
local function on(event, pattern, callback)
	api.nvim_create_autocmd(event, { group = group, pattern = pattern, callback = callback })
end

------------------------------------------------------command_line
-- Show the command line only while it is used
for event, height in pairs({ CmdlineEnter = 1, CmdlineLeave = 0 }) do
	on(event, "*", function()
		vim.o.cmdheight = height
	end)
end

-------------------------------------------------working_directory
-- `nvim some/dir` also changes into that directory
on("VimEnter", "*", function()
	vim.schedule(function()
		local dir = fn.argv(0):gsub("^oil://", "")
		if fn.isdirectory(dir) == 1 then
			vim.cmd.cd(dir)
		end
	end)
end)

------------------------------------------resume_cursor_last_place
on({ "BufWinEnter", "FileType" }, "*", function()
	if vim.list_contains({ "quickfix", "nofile", "help", "terminal" }, vim.bo.buftype) then
		return
	end
	if vim.list_contains({ "gitcommit", "gitrebase", "svn", "hgcommit" }, vim.bo.filetype) then
		-- Always write commit messages from the top
		vim.cmd("normal! gg")
		return
	end

	local last, total = api.nvim_buf_get_mark(0, '"')[1], api.nvim_buf_line_count(0)
	-- Already moved (nvim +10 file), or the last place no longer exists
	if fn.line(".") > 1 or last == 0 or last > total then
		return
	end

	-- Center the line, but do not scroll past the end of the file
	local height = api.nvim_win_get_height(0)
	if total <= height then
		vim.cmd('normal! g`"')
	elseif total - last > (height - 1) / 2 - 1 then
		vim.cmd('normal! g`"zz')
	else
		vim.cmd([[normal! G'"<c-e>]])
	end
end)

--------------------------------------------------------------help
-- Open help in full screen, q to quit
on("FileType", "help", function(ev)
	vim.cmd.only()
	vim.keymap.set("n", "q", "<Cmd>lua MiniBufremove.delete()<CR>", { buf = ev.buf, desc = "quit help screen" })
end)

----------------------------------------------------------messages
-- No border around the message window
on("FileType", "msg", function()
	local win = api.nvim_get_current_win()
	vim.schedule(function()
		if api.nvim_win_is_valid(win) and api.nvim_win_get_config(win).relative ~= "" then
			api.nvim_win_set_config(win, { border = "none" })
		end
	end)
end)
