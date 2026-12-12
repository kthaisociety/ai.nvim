local config = require("insitu.config")

local M = {}

function M.setup()
	vim.api.nvim_create_user_command("InsituToggleStatus", function()
		local on = config.toggle("show_task_status")
		vim.notify(
			"insitu: task status " .. (on and "on" or "off"),
			vim.log.levels.INFO
		)
	end, { desc = "Toggle the task status line of every decorated task" })
end

return M
