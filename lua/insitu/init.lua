local commands = require("insitu.commands")
local config = require("insitu.config")
local keymaps = require("insitu.keymaps")
local ui = require("insitu.ui")

local M = {}

function M.setup(opts)
	local cfg = config.setup(opts)
	ui.setup()
	if cfg.keymaps then
		keymaps.setup()
	end
	if cfg.commands then
		commands.setup()
	end
end

return M
