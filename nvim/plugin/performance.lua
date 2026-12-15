-------------------------------------------------------performance
local ts = vim.treesitter

---------------------------------------------------------------cmp
-- nvim-cmp builds an actual line context just to reset it to an empty sentinel.
-- Clone a clean sentinel instead, with independent caches and fresh identity/time.
local context = require("cmp.context")
local next_id = require("cmp.utils.misc").id
local empty = context.empty()
empty.cursor_line, empty.cursor_before_line, empty.cursor_after_line = "", "", ""
context.empty = function()
	local result = vim.deepcopy(empty)
	result.id = next_id("cmp.context.new")
	result.time = vim.uv.now()
	result.filetype = vim.bo.filetype
	return result
end

--------------------------------------------------------hipatterns
-- MiniHipatterns' configured patterns otherwise test every byte of long lines.
-- Find literal candidates first, then apply the original pattern at that position.
-- Anchoring retains word boundaries, capture positions, and string.find's return values.
local find = string.find
local literals = {
	["%f[%w]()FIX()%f[%W]"] = "FIX",
	["%f[%w]()TODO()%f[%W]"] = "TODO",
	["%f[%w]()NOTE()%f[%W]"] = "NOTE",
	["#%x%x%x%x%x%x%f[%X]"] = "#",
}
string.find = function(text, pattern, init, plain)
	local literal = not plain and literals[pattern]
	if not literal then
		return find(text, pattern, init, plain)
	end
	local pos = find(text, literal, init, true)
	while pos do
		if find(text, "^" .. pattern, pos) then
			return find(text, "^" .. pattern, pos)
		end
		pos = find(text, literal, pos + 1, true)
	end
end

---------------------------------------------treesitter_injections
-- Do not scan an entire syntax tree for injections whose parsers cannot be loaded.
-- Keep dynamic languages, filenames, conditional rules, and available targets intact.
local function available(lang)
	local ok, loaded = pcall(ts.language.add, lang)
	return ok and loaded
end

local function needs_injections(query)
	if
		vim.list_contains(query.captures, "injection.language")
		or vim.list_contains(query.captures, "injection.filename")
	then
		return true
	end
	for _, directives in pairs(query.info.patterns) do
		local name, key, lang = unpack(directives[1])
		if #directives ~= 1 or name ~= "set!" or key ~= "injection.language" or type(lang) ~= "string" then
			return true
		end
		lang = lang:gsub("%s+", ""):lower():gsub("-", "_")
		if available(lang) or available(ts.language.get_lang(lang) or lang) then
			return true
		end
	end
	return false
end

local LanguageTree = require("vim.treesitter.languagetree")
local new = LanguageTree.new
LanguageTree.new = function(...)
	local tree = new(...)
	if tree._injection_query and not needs_injections(tree._injection_query) then
		tree._injection_query = nil
	end
	return tree
end
