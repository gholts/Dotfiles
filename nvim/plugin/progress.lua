----------------------------------------------ghostty_progress_bar
-- Show LSP progress in the terminal's own progress bar
local group = vim.api.nvim_create_augroup("progress", {})
local tasks = {}

--------------------------------------------------helper_functions
-- state: 0 hidden, 1 percentage, 3 busy
local function send(state, percent)
	io.stderr:write(("\27]9;4;%d;%d\7"):format(state, percent))
end

------------------------------------------------------lsp_progress
vim.api.nvim_create_autocmd("LspProgress", {
	group = group,
	callback = function(ev)
		local value = ev.data.params.value
		if not value then
			return
		end

		local id = ev.data.client_id .. ":" .. ev.data.params.token
		if value.kind == "end" then
			tasks[id] = nil
		else
			tasks[id] = value.percentage or "indeterminate"
		end

		-- Average of all running tasks
		local count, total, indeterminate = 0, 0, false
		for _, percent in pairs(tasks) do
			count = count + 1
			if type(percent) == "number" then
				total = total + percent
			else
				indeterminate = true
			end
		end

		if count == 0 then
			send(0, 0)
		elseif indeterminate and total == 0 then
			send(3, 0)
		else
			send(1, math.floor(total / count))
		end
	end,
})

-----------------------------------------------------clear_on_exit
vim.api.nvim_create_autocmd("VimLeave", {
	group = group,
	callback = function()
		send(0, 0)
	end,
})
