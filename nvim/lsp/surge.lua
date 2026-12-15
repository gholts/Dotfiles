-------------------------------------------------------------surge
-- No workspace root: main profiles and detached files share one server.
return {
	cmd = { "/Applications/Surge.app/Contents/Applications/surge-cli", "lsp", "--stdio" },
	filetypes = { "surge", "surge.module", "surge.ruleset" },
	-- Compound filetypes share syntax/ftplugin; the server uses hyphenated IDs.
	get_language_id = function(_, filetype)
		return (filetype:gsub("%.", "-"))
	end,
}
