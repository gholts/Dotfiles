-------------------------------------------------------------icons
require("mini.icons").setup()
MiniIcons.mock_nvim_web_devicons()

-----------------------------------------------------------editing
require("mini.bufremove").setup()
require("mini.splitjoin").setup()
require("mini.pairs").setup()

----------------------------------------------------------surround
-- Empty keys are disabled
require("mini.surround").setup({
	mappings = {
		add = "S",
		delete = "ds",
		replace = "cs",
		find = "",
		find_left = "",
		highlight = "",
		suffix_last = "",
		suffix_next = "",
	},
	search_method = "cover_or_next",
	silent = true,
})

-------------------------------------------------------indentscope
require("mini.indentscope").setup({
	mappings = { object_scope = "", object_scope_with_border = "", goto_top = "", goto_bottom = "" },
	-- On a function header, show the scope of its body
	options = { try_as_border = true },
	symbol = "│",
})

--------------------------------------------------------------move
require("mini.move").setup({
	mappings = {
		left = "<D-h>",
		right = "<D-l>",
		down = "<D-j>",
		up = "<D-k>",
		line_left = "<D-h>",
		line_right = "<D-l>",
		line_down = "<D-j>",
		line_up = "<D-k>",
	},
})

--------------------------------------------------------hipatterns
-- plugin/performance.lua lists these patterns too, keep both in sync
local hipatterns = require("mini.hipatterns")
hipatterns.setup({
	highlighters = {
		fix = { pattern = "%f[%w]()FIX()%f[%W]", group = "MiniHipatternsFixme" },
		todo = { pattern = "%f[%w]()TODO()%f[%W]", group = "MiniHipatternsTodo" },
		note = { pattern = "%f[%w]()NOTE()%f[%W]", group = "MiniHipatternsNote" },
		hex_color = hipatterns.gen_highlighter.hex_color(),
	},
})
