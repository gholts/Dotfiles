------------------------------------------------------smear_cursor
require("smear_cursor").setup({
	stiffness = 0.5,
	trailing_stiffness = 0.5,
	matrix_pixel_threshold = 0.5,
})

----------------------------------------------------------------gx
require("gx").setup({
	open_browser_app = "true",
	open_callback = vim.ui.open,
	handler_options = { select_for_search = true },
})

------------------------------------------------------------tabout
require("tabout").setup({ completion = false })
