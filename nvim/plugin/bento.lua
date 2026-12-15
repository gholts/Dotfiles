-------------------------------------------------------------bento
require("bento").setup({
	lock_char = "",
	ui = { floating = { minimal_menu = "dashed" } },
})

--------------------------------------------------------------keys
local api = require("bento.api")

api.register_expand_key(";")
api.register_last_buffer_key(";")
api.register_collapse_key("<Esc>")
api.register_prev_page_key("[")
api.register_next_page_key("]")

-----------------------------------------------------------actions
-- name = { key, color }
for name, spec in pairs({
	open = { "<CR>", "Hint" },
	delete = { "<BS>", "Error" },
	vsplit = { "|", "Info" },
	split = { "_", "Info" },
	lock = { "*", "Warn" },
}) do
	api.register_action(name, {
		key = spec[1],
		action = api.actions[name],
		hl = "DiagnosticVirtualText" .. spec[2],
	})
end
api.set_default_action("open")
