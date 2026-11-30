local M = {}

function M.check()
	vim.health.start("ai.nvim")
	local bin = require("ai.agent.harness").get().cmd[1]
	if vim.fn.executable(bin) == 1 then
		vim.health.ok(bin .. " found")
	else
		vim.health.error(bin .. " not in PATH", "Install it or set `harness`")
	end
end

return M
