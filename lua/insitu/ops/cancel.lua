local task = require("insitu.task")

---Cancel the agent's currently running task
---@param agent_id integer
return function(agent_id)
	--TODO: decide if cancelling pauses the agent's task queue
	local t = task.get_active_task(agent_id)
	if t then
		-- the task stays, with whatever the agent managed to answer
		t.cancel_agent()
	else
		vim.notify("No agent to cancel", vim.log.levels.INFO)
	end
end
