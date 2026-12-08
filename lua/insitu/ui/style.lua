local M = {}

M.groups = {
	initializing = "Insitu_initializing",
	idle = "Insitu_idle",
	running = "Insitu_running",
	done = "Insitu_done",
}

function M.group(state)
	return M.groups[state] or "Insitu_idle"
end

function M.label(id)
	return " " .. tostring(id) .. " "
end

return M
