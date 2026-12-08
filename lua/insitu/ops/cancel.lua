local task = require("insitu.task")

---Closes the task under the cursor
---@param agent_id integer?
return function(agent_id)
	local t
	if agent_id then
		t = task.get_active_task(agent_id)
	else
		t = task.get_from_cursor()
	end
	if t then
		t.close()
	else
		vim.notify("No agent to cancel", vim.log.levels.INFO)
	end
end
