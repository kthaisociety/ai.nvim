local config = require("ai.config")
local system = require("ai.prompt.system")

local M = {}

---@class ai.Harness
---@field cmd string[] command that starts the ACP agent
---@field env? table<string, string> extra process environment
---@field modes table<ai.Access, string> agent mode id per access

---@type table<string, ai.Harness>
local presets = {
	opencode = {
		cmd = { "opencode", "acp" },
		env = {
			OPENCODE_CONFIG_CONTENT = vim.json.encode({
				agents = {
					ai = {
						mode = "primary",
						system = system,
						permissions = {
							{
								action = "edit",
								resource = "*",
								effect = "deny",
							},
							{
								action = "shell",
								resource = "*",
								effect = "deny",
							},
						},
					},
				},
			}),
		},
		modes = { read = "ai", write = "build" },
	},
}

---@return ai.Harness
function M.get()
	local harness = config.get().harness
	if type(harness) ~= "string" then
		return harness
	end
	return presets[harness] or error("unknown harness " .. harness, 0)
end

return M
