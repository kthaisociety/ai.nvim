local config = require("insitu.config")
local system = require("insitu.prompt.system")

local M = {}

-- opencode appends instruction files to its own prompt, an agent's system
-- replaces it
local instructions = vim.fn.tempname() .. ".md"
vim.fn.writefile(vim.split(system, "\n"), instructions)

---@class insitu.Harness
---@field cmd string[] command that starts the ACP agent
---@field env? table<string, string> extra process environment
---@field modes table<insitu.Access, string> agent mode id per access

---@type table<string, insitu.Harness>
local presets = {
	opencode = {
		cmd = { "opencode", "acp" },
		env = {
			OPENCODE_CONFIG_CONTENT = vim.json.encode({
				instructions = { instructions },
				agents = {
					insitu = {
						mode = "primary",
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
		modes = { read = "insitu", write = "build" },
	},
}

---@return insitu.Harness
function M.get()
	local harness = config.get().harness
	if type(harness) ~= "string" then
		return harness
	end
	return presets[harness] or error("unknown harness " .. harness, 0)
end

return M
