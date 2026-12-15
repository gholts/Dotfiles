local g, o = vim.g, vim.o

-----------------------------------------------------------globals
g.mapleader = " " -- remap leader key
g.maplocalleader = "," -- remap local leader key
g.matchparen_timeout = 20 -- bracket search limit in ms, default can block a redraw for 300
g.matchparen_insert_timeout = 10 -- same, while inserting
g.undotree_WindowLayout = 1 -- tree on the left, diff below it
g.undotree_DiffAutoOpen = 1
g.undotree_SetFocusWhenToggle = 1

-- Over ssh, copy through the terminal
if vim.env.NVIM_APPNAME == "nvim-remote" then
	g.clipboard = "osc52"
end

----------------------------------------------------------------ui
o.number = true -- line number
o.wrap = false -- line wrapping
o.scrolloff = 10 -- add n(10) line offset from the windows edge
o.smoothscroll = true -- scroll wrapped text by screen line
o.splitkeep = "screen" -- make split keep same line
o.termguicolors = true -- true color
o.winborder = "single" -- border of floating windows
o.cmdheight = 0 -- hide command line until it is used
vim.opt.messagesopt:append("timeout:3000") -- how long a message stays, in ms

-------------------------------------------------------indentation
o.tabstop = 4 -- what tab character occupies looks like
o.softtabstop = 4 -- in I, make <Tab> like 4 spaces
o.shiftwidth = 4 -- how many space for indent
o.expandtab = true -- make <Tab> actually type space
o.smartindent = true -- like smart indent

-----------------------------------------------------------editing
o.clipboard = "unnamedplus" -- make (y),(p) directly work with system clipboard
o.ignorecase = true -- case insensitive search
o.smartcase = true -- unless the search has an uppercase letter
o.undofile = true -- persistent undo

----------------------------------------------------------messages
-- Neovim's new message UI, shown in a floating window
require("vim._core.ui2").enable({ msg = { targets = "msg" } })
