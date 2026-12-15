---------------------------------------------------------------cmp
local cmp = require("cmp")
local colors = require("cmp-tailwind-colors")
local map, sources = cmp.mapping, cmp.config.sources

---------------------------------------------------tailwind_colors
-- Show a color block next to Tailwind classes
colors.setup({
	enable_alpha = true,
	format = function(color)
		return { fg = color, text = " ██" }
	end,
})

--------------------------------------------------helper_functions
local function window(opts)
	return vim.tbl_extend("force", {
		border = "single",
		winblend = 0,
		winhighlight = "Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:PmenuSel,Search:None",
	}, opts)
end

-------------------------------------------------------insert_mode
cmp.setup({
	mapping = map.preset.insert({
		["<C-p>"] = map.select_prev_item({ behavior = cmp.SelectBehavior.Select }),
		["<C-n>"] = map.select_next_item({ behavior = cmp.SelectBehavior.Select }),
		["<C-CR>"] = map.complete(),
		["<C-d>"] = map.complete(),
		["<Tab>"] = map.confirm({ select = true }),
		["<CR>"] = map.confirm({ select = true }),
	}),
	-- Words from the buffer only when LSP and path have nothing
	sources = sources({ { name = "nvim_lsp" }, { name = "path" } }, { { name = "buffer", keyword_length = 7 } }),
	formatting = {
		fields = { "kind", "abbr", "menu" },
		format = function(entry, item)
			-- Kind goes to the right, the left column is only for color blocks
			item.menu, item.menu_hl_group = item.kind, "CmpItemKind" .. item.kind
			item = colors.format(entry, item)
			if not (item.kind_hl_group or ""):find("^cmp_tailwind_colors_") then
				item.kind, item.kind_hl_group = "", ""
			end
			return item
		end,
	},
	window = {
		completion = window({ max_height = 10, scrollbar = true, scrolloff = 3, side_padding = 0 }),
		documentation = window({ max_height = 10 }),
	},
})

------------------------------------------------------command_line
-- Search
cmp.setup.cmdline({ "/", "?" }, {
	mapping = map.preset.cmdline(),
	sources = { { name = "buffer" } },
	window = { completion = window({ max_height = 4 }) },
})

-- Commands
cmp.setup.cmdline(":", {
	mapping = map.preset.cmdline(),
	sources = sources({ { name = "path" } }, { { name = "cmdline" } }),
	window = { completion = window({ max_height = 5 }) },
})
