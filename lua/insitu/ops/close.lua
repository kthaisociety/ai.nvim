local task = require("insitu.task")

---Closes the task under the cursor.
---Use cases:
---If the task is running the agent will cancel and the task will close.
---If the task is done (no agent running), the task will close.
return function()
	local t = task.get_from_cursor()
	if t then
		t.close()
	else
		vim.notify("No task to close", vim.log.levels.INFO)
	end
end
