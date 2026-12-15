-----------------------------------------------------git_diff_view
-- Inline diff of the current buffer against HEAD
-- The buffer stays editable, the view follows each change
local api, ts = vim.api, vim.treesitter
local ns = api.nvim_create_namespace("gitdiff")
local M, views = {}, {}

--------------------------------------------------------------diff
-- Lines of the file at HEAD, nil when git does not have it
local function committed(buf)
	local file = vim.uv.fs_realpath(api.nvim_buf_get_name(buf))
	if vim.bo[buf].buftype ~= "" or not file then
		return
	end
	local rev = "HEAD:./" .. vim.fs.basename(file)
	local out = vim.system({ "git", "-C", vim.fs.dirname(file), "cat-file", "--filters", rev }):wait()
	return out.code == 0 and vim.split(out.stdout:gsub("\r\n", "\n"):gsub("\n$", ""), "\n") or nil
end

-- List of { old line, old count, new line, new count }
local function diff(old, new)
	return vim.text.diff(table.concat(old, "\n") .. "\n", table.concat(new, "\n") .. "\n", {
		result_type = "indices",
		algorithm = "histogram",
		indent_heuristic = true,
	})
end

-----------------------------------------------------changed_words
-- Split a line into words, spaces and single symbols
local function tokenize(line)
	local tokens, pos = {}, 1
	while pos <= #line do
		local token = line:match("^[%w_\128-\255]+", pos) or line:match("^%s+", pos) or line:sub(pos, pos)
		tokens[#tokens + 1] = token
		pos = pos + #token
	end
	return #tokens > 0 and tokens or { "" }
end

-- Byte ranges that differ between two lines
local function changed_words(old, new)
	local a, b = tokenize(old), tokenize(new)
	local function range(tokens, first, count)
		local from = #table.concat(tokens, "", 1, first - 1)
		return { from, from + #table.concat(tokens, "", first, first + count - 1) }
	end

	local removed, added = {}, {}
	for _, hunk in ipairs(diff(a, b)) do
		if hunk[2] > 0 then
			removed[#removed + 1] = range(a, hunk[1], hunk[2])
		end
		if hunk[4] > 0 then
			added[#added + 1] = range(b, hunk[3], hunk[4])
		end
	end
	return removed, added
end

-------------------------------------------syntax_of_deleted_lines
-- Deleted lines are virtual text, so Neovim does not color them
-- Both functions return the highlight groups of each byte in a row
local function treesitter_groups(view, row)
	local groups = {}
	view.parser:for_each_tree(function(tree, language)
		local lang = language:lang()
		local query = ts.query.get(lang, "highlights")
		if not query then
			return
		end
		for id, node, metadata in query:iter_captures(tree:root(), view.buf, row, row + 1) do
			local name = query.captures[id]
			if name:sub(1, 1) ~= "_" then
				local range = ts.get_range(node, view.buf, metadata[id])
				local from = range[1] < row and 0 or range[2]
				local to = range[4] > row and #view.lines[row + 1] or range[5]
				for col = from + 1, range[1] <= row and range[4] >= row and to or 0 do
					groups[col] = groups[col] or {}
					table.insert(
						groups[col],
						-- Later groups win, so low priority goes first
						(metadata.priority or 100) < 100 and 1 or #groups[col] + 1,
						"@" .. name .. "." .. lang
					)
				end
			end
		end
	end)
	return groups
end

-- Same, for files without a treesitter parser
local function syntax_groups(view, row)
	return api.nvim_buf_call(view.buf, function()
		local groups = {}
		for col = 1, #view.lines[row + 1] do
			local name = vim.fn.synIDattr(vim.fn.synIDtrans(vim.fn.synID(row + 1, col, 1)), "name")
			groups[col] = name ~= "" and { name } or nil
		end
		return groups
	end)
end

-- Text chunks of one deleted line, split where the colors change
local function deleted_line(view, number, words)
	local line = view.lines[number]
	view.groups[number] = view.groups[number] or (view.parser and treesitter_groups or syntax_groups)(view, number - 1)

	local chunks, last = {}, nil
	for col = 1, #line do
		local groups = vim.list_extend({}, view.groups[number][col] or {})
		groups[#groups + 1] = "GitDiffDelete"
		for _, word in ipairs(words or {}) do
			if col > word[1] and col <= word[2] then
				groups[#groups + 1] = "GitDiffDeleteWord"
			end
		end
		local key = table.concat(groups, " ")
		if key ~= last then
			chunks[#chunks + 1] = { "", groups }
			last = key
		end
		chunks[#chunks][1] = chunks[#chunks][1] .. line:sub(col, col)
	end
	-- An empty last chunk extends the background to the window edge
	chunks[#chunks + 1] = { "", "GitDiffDelete" }
	return chunks
end

------------------------------------------------------------render
-- Draw the whole diff, return the number of changes
local function render(buf)
	local view, lines = views[buf], api.nvim_buf_get_lines(buf, 0, -1, false)
	local hunks = diff(view.lines, lines)
	api.nvim_buf_clear_namespace(buf, ns, 0, -1)

	for _, hunk in ipairs(hunks) do
		local old, old_count, new, new_count = unpack(hunk)
		local deleted = {}
		for i = 0, math.max(old_count, new_count) - 1 do
			local removed, added
			-- Compare words only when lines pair up one to one
			if old_count == new_count then
				removed, added = changed_words(view.lines[old + i], lines[new + i])
			end
			if i < old_count then
				deleted[#deleted + 1] = deleted_line(view, old + i, removed)
			end
			if i < new_count then
				api.nvim_buf_set_extmark(buf, ns, new + i - 1, 0, {
					end_row = new + i,
					hl_group = "GitDiffAdd",
					hl_eol = true,
					priority = 50,
					strict = false,
				})
				for _, word in ipairs(added or {}) do
					api.nvim_buf_set_extmark(buf, ns, new + i - 1, word[1], {
						end_col = word[2],
						hl_group = "GitDiffAddWord",
						priority = 51,
					})
				end
			end
		end
		if old_count > 0 then
			-- Deleted lines hang below the line before the change
			local previous = new_count > 0 and new - 1 or new
			api.nvim_buf_set_extmark(buf, ns, math.max(previous - 1, 0), 0, {
				virt_lines = deleted,
				virt_lines_above = previous == 0,
				virt_lines_overflow = "auto",
			})
			-- Lines above the first line stay hidden until scrolled into view
			for _, win in ipairs(previous == 0 and vim.fn.win_findbuf(buf) or {}) do
				api.nvim_win_call(win, function()
					if vim.fn.line("w0") == 1 then
						vim.fn.winrestview({ topfill = old_count })
					end
				end)
			end
		end
	end
	return #hunks
end

------------------------------------------------------------toggle
local function close(buf)
	local view = views[buf]
	views[buf] = nil
	api.nvim_del_augroup_by_id(view.group)
	api.nvim_buf_delete(view.buf, { force = true })
	api.nvim_buf_clear_namespace(buf, ns, 0, -1)
end

function M.toggle()
	local buf = api.nvim_get_current_buf()
	if views[buf] then
		return close(buf)
	end

	local lines = committed(buf)
	if not lines then
		return vim.notify("No git diff")
	end

	-- The hidden buffer holds the old text to get its syntax colors
	local view = { lines = lines, groups = {}, buf = api.nvim_create_buf(false, true) }
	views[buf] = view
	api.nvim_buf_set_lines(view.buf, 0, -1, false, lines)
	local highlighter = ts.highlighter.active[buf]
	if highlighter then
		view.parser = ts.get_parser(view.buf, highlighter.tree:lang())
		view.parser:parse(true)
	else
		vim.bo[view.buf].syntax = vim.bo[buf].syntax
	end

	view.group = api.nvim_create_augroup("gitdiff" .. buf, {})
	api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "BufReadPost" }, {
		group = view.group,
		buf = buf,
		callback = function()
			render(buf)
		end,
	})
	api.nvim_create_autocmd("BufWipeout", {
		group = view.group,
		buf = buf,
		callback = function()
			close(buf)
		end,
	})

	if render(buf) == 0 then
		close(buf)
		vim.notify("No git diff")
	end
end

return M
