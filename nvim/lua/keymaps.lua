local map = vim.keymap.set

--------------------------------------------------helper_functions
-- Run normal mode keys without moving the cursor or the screen
local function keep_view(keys)
	return function()
		local view = vim.fn.winsaveview()
		vim.cmd("normal! " .. keys)
		vim.fn.winrestview(view)
	end
end

---------------------------------------------------general_keymaps
map("x", "p", "P", { desc = "paste without yanking" })
map({ "n", "v" }, "gl", "g_", { desc = "jump to last character of the line" })
map({ "n", "v" }, "gh", "^", { desc = "jump to first character of the line" })
map("i", "<C-n>", "<Nop>", { desc = "disable default C-n" })
map("i", "<C-p>", "<Nop>", { desc = "disable default C-p" })
map("n", "<leader>h", "q:", { desc = "open command history" })
map("n", "<C-0>", keep_view("ggVGy"), { desc = "copy full text" })
map("n", "<C-=>", keep_view("ggVG="), { desc = "format indent" })
map("n", "<leader>t", function()
	local flipped = ({ ["true"] = "false", ["false"] = "true" })[vim.fn.expand("<cword>")]
	if flipped then
		vim.cmd('normal! "_ciw' .. flipped)
	end
end, { desc = "switch boolean" })

------------------------------------------file_&_neovim_operations
map("n", "<leader>ro", "<Cmd>source<CR>", { desc = "source configs" })
map("n", "<leader>s", "<Cmd>write<CR>", { desc = "save" })
map("n", "<leader>qq", "<Cmd>quit<CR>", { desc = "quit" })
map("n", "<Bslash>q", "<Cmd>quit!<CR>", { desc = "force quit" })

-----------------------------------window,_tab_&_buffer_management
-- Buffer & Tab
map("n", "<leader>w", "<Cmd>lua MiniBufremove.delete()<CR>", { desc = "close current buffer" })
map("n", "gn", "<Cmd>tabnew<CR>", { desc = "open new tab" })
map("n", "gw", "<Cmd>tabclose<CR>", { desc = "close tab" })

-- Window Split
map("n", "sv", "<Cmd>vsplit<CR>", { desc = "split window vertically" })
map("n", "sh", "<Cmd>split<CR>", { desc = "split window horizontally" })
map("n", "sc", "<Cmd>close<CR>", { desc = "close current window" })
map("n", "so", "<Cmd>wincmd o<CR>", { desc = "close all other windows (only)" })

-- Window Navigation
map("n", "<leader><Tab>", "<Cmd>wincmd w<CR>", { desc = "switch to next window" })
map("n", "<A-h>", "<Cmd>wincmd h<CR>", { desc = "go to left window" })
map("n", "<A-j>", "<Cmd>wincmd j<CR>", { desc = "go to lower window" })
map("n", "<A-k>", "<Cmd>wincmd k<CR>", { desc = "go to upper window" })
map("n", "<A-l>", "<Cmd>wincmd l<CR>", { desc = "go to right window" })

-- Window Resizing
map("n", "<C-Up>", "<Cmd>resize +2<CR>", { desc = "increase window height" })
map("n", "<C-Down>", "<Cmd>resize -2<CR>", { desc = "decrease window height" })
map("n", "<C-Left>", "<Cmd>vertical resize -2<CR>", { desc = "decrease window width" })
map("n", "<C-Right>", "<Cmd>vertical resize +2<CR>", { desc = "increase window width" })
map("n", "<leader>=", "<Cmd>wincmd =<CR>", { desc = "equalize window sizes" })

-----------------------------------------------------------plugins
map("n", "-", "<Cmd>Oil<CR>", { desc = "open oil" })
map("n", "<C-c>", function()
	require("oil").open_float(nil, { preview = { vertical = true, split = "belowright" } })
end, { desc = "toggle oil float" })
map("n", "<D-C-v>", "<Cmd>UndotreeToggle<CR>", { desc = "toggle undotree" })
map({ "n", "x" }, "gx", "<Cmd>Browse<CR>", { desc = "open link under cursor" })

---------------------------------------------------------------fzf
map("n", "<C-'>", "<Cmd>FzfLua<CR>", { desc = "open fzf-lua" })
map("n", "<C-/>", "<Cmd>FzfLua files<CR>", { desc = "fuzzy file search fzf-lua" })
map("n", "<C-f>", "<Cmd>FzfLua grep<CR>", { desc = "fuzzy rg search fzf-lua" })
map("n", "<C-h>", "<Cmd>FzfLua helptags<CR>", { desc = "fuzzy documentations search fzf-lua" })

---------------------------------------------------------------git
map("n", "<leader>gb", "<Cmd>FzfLua git_bcommits<CR>", { desc = "fuzzy git commits" })
map("n", "<leader>gs", "<Cmd>FzfLua git_status<CR>", { desc = "fuzzy git status" })
map("n", "<leader>gd", function()
	require("gitdiff").toggle()
end, { desc = "toggle git diff view" })

-------------------------------------------------------diagnostics
map("n", "<leader>xx", "<Cmd>FzfLua diagnostics_document<CR>", { desc = "fuzzy error search fzf-lua" })
map("n", "<leader>xX", "<Cmd>FzfLua diagnostics_workspace<CR>", { desc = "fuzzy workspace error search fzf-lua" })
map("n", "<leader>vt", function()
	local enabled = not vim.diagnostic.config().virtual_text
	vim.diagnostic.config({ virtual_text = enabled })
	print("Virtual Text: " .. tostring(enabled))
end, { desc = "toggle diagnostic virtual text" })
