local api, ts = vim.api, vim.treesitter

-- Neovim 0.12's cursor lookup queries a whole line, then filters by column.
-- Constrain the query itself on long lines; retain the native tree and captures.
local get_captures = ts.get_captures_at_pos
ts.get_captures_at_pos = function(buf, row, col)
	buf = buf == 0 and api.nvim_get_current_buf() or buf
	local highlighter = ts.highlighter.active[buf]
	if not highlighter or row < 0 or row >= api.nvim_buf_line_count(buf) then
		return {}
	end
	local length = api.nvim_buf_get_offset(buf, row + 1) - api.nvim_buf_get_offset(buf, row)
	if length < 4096 then
		return get_captures(buf, row, col)
	end

	local matches = {}
	highlighter.tree:for_each_tree(function(tree, language)
		if not tree or not ts.is_in_node_range(tree:root(), row, col) then
			return
		end
		local query = highlighter:get_query(language:lang()):query()
		if not query then
			return
		end
		for id, node, metadata, match in
			query:iter_captures(tree:root(), buf, row, row, { start_col = col, end_col = col + 1 })
		do
			if ts.is_in_node_range(node, row, col) then
				local _, pattern = match:info()
				matches[#matches + 1] = {
					capture = query.captures[id],
					lang = language:lang(),
					metadata = metadata,
					id = id,
					pattern_id = pattern,
				}
			end
		end
	end)
	return matches
end

-- nvim-cmp builds an actual line context just to reset it to an empty sentinel.
-- Clone a clean sentinel instead, with independent caches and fresh identity/time.
local context = require("cmp.context")
local empty = context.empty()
empty.cursor_line, empty.cursor_before_line, empty.cursor_after_line = "", "", ""
local next_id = require("cmp.utils.misc").id
context.empty = function()
	local result = vim.deepcopy(empty)
	result.id = next_id("cmp.context.new")
	result.time = vim.uv.now()
	result.filetype = vim.bo.filetype
	return result
end

-- Bound automatic bracket searches; the default can block each redraw for 300 ms.
vim.g.matchparen_timeout = 20
vim.g.matchparen_insert_timeout = 10

-- MiniHipatterns' configured patterns otherwise test every byte of long lines.
-- Find literal candidates first, then apply the original pattern at that position.
-- Anchoring retains word boundaries, capture positions, and string.find's return values.
local find = string.find
local prefixes = {
	["%f[%w]()FIX()%f[%W]"] = "FIX",
	["%f[%w]()TODO()%f[%W]"] = "TODO",
	["%f[%w]()NOTE()%f[%W]"] = "NOTE",
	["#%x%x%x%x%x%x%f[%X]"] = "#",
}
string.find = function(text, pattern, init, plain)
	local prefix = not plain and prefixes[pattern]
	if not prefix then
		return find(text, pattern, init, plain)
	end
	local pos = find(text, prefix, init, true)
	while pos do
		if find(text, "^" .. pattern, pos) then
			return find(text, "^" .. pattern, pos)
		end
		pos = find(text, prefix, pos + 1, true)
	end
	return nil
end

-- Do not scan an entire syntax tree for injections whose parsers cannot be loaded.
-- Keep dynamic languages, filenames, conditional rules, and available targets intact.
local function available(lang)
	local ok, loaded = pcall(ts.language.add, lang)
	return ok and loaded
end

local LanguageTree = require("vim.treesitter.languagetree")
local new_tree = LanguageTree.new
LanguageTree.new = function(...)
	local tree = new_tree(...)
	local query = tree._injection_query
	if not query then
		return tree
	end
	for _, capture in ipairs(query.captures) do
		if capture == "injection.language" or capture == "injection.filename" then
			return tree
		end
	end
	for _, predicates in pairs(query.info.patterns) do
		local directive = predicates[1]
		if
			#predicates ~= 1
			or directive[1] ~= "set!"
			or directive[2] ~= "injection.language"
			or type(directive[3]) ~= "string"
		then
			return tree
		end
		local lang = directive[3]:gsub("%s+", ""):lower():gsub("-", "_")
		if available(lang) then
			return tree
		end
		local alias = ts.language.get_lang(lang)
		if alias and alias ~= lang and available(alias) then
			return tree
		end
	end
	-- A pattern without directives cannot set a language; dynamic captures were checked above.
	tree._injection_query = nil
	return tree
end
