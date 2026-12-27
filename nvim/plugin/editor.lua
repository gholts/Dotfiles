----------------------------------------------------------------gx
require("gx").setup({
	open_browser_app = "true",
	open_callback = vim.ui.open,
	handler_options = { select_for_search = true },
})

------------------------------------------------------------tabout
require("tabout").setup({ completion = false })
