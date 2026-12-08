local agents = require("ai.agent")
local float = require("ai.ui.float")
local state = require("ai.agent.state")

local HEADERS = {
	user = "# You",
	thought = "# Thinking",
	agent = "# Agent",
	tool = "# Tools",
}

---Opens the selected agent's session in a float. Again focuses it
return function()
	local agent = agents.get_agent(state.get_selected())
	if not agent then
		return vim.notify("no agent selected", vim.log.levels.ERROR)
	end

	local parts = {}
	local role
	for _, chunk in ipairs(agent.history) do
		if chunk.role ~= role then
			role = chunk.role
			parts[#parts + 1] = "\n\n" .. HEADERS[role] .. "\n\n"
		end
		parts[#parts + 1] = role == "tool" and "- " .. chunk.text .. "\n"
			or chunk.text
	end
	float.open(vim.split(vim.trim(table.concat(parts)), "\n"), "history")
end
