-----------------------------------------------------------conform
local prettier, shfmt = { "prettierd" }, { "shfmt" }

require("conform").setup({
	format_on_save = { timeout_ms = 500, lsp_format = "fallback" },
	formatters_by_ft = {
		applescript = { "applescript" },
		astro = prettier,
		bash = shfmt,
		css = prettier,
		html = prettier,
		javascript = prettier,
		lua = { "stylua" },
		markdown = prettier,
		python = { "ruff_fix" },
		sh = shfmt,
		toml = { "taplo" },
		typescript = prettier,
		yaml = prettier,
		zsh = shfmt,
	},
	formatters = {
		prettierd = { prepend_args = { "--tab-width=4", "--no-use-tabs" } },
		-- Uses osacompile -> osadecompile to enforce Apple's official stylistic guidelines.
		applescript = {
			command = "sh",
			args = {
				"-c",
				'd=$(mktemp -d) && osacompile -o "$d/a.scpt" "$1" && s=$(osadecompile "$d/a.scpt") && printf "%s\\n" "$s" >"$1"; e=$?; rm -rf "$d"; exit $e',
				"--",
				"$FILENAME",
			},
			stdin = false,
		},
	},
})
