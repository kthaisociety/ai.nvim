--defines the colors the icon uses.

local M = {}

--only apply if user has not personal configuration
function M.setup()
	vim.api.nvim_set_hl(0, "Insitu_initializing", {
		default = true,
		link = "Comment",
	})

	vim.api.nvim_set_hl(0, "Insitu_idle", {
		default = true,
		link = "DiagnosticHint",
	})

	vim.api.nvim_set_hl(0, "Insitu_running", {
		default = true,
		link = "DiagnosticOk",
	})

	vim.api.nvim_set_hl(0, "Insitu_done", {
		default = true,
		link = "DiagnosticWarn",
	})

	-- layered over the state color
	vim.api.nvim_set_hl(0, "Insitu_selected", {
		default = true,
		reverse = true,
	})

	vim.api.nvim_set_hl(0, "Insitu_history_prompt", {
		default = true,
		link = "CursorLine",
	})
end

return M
