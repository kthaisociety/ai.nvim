local context = require("ai.prompt.context")
local prompt = require("ai.prompt")
local selection = require("ai.selection")
local task = require("ai.task")

---Uses the selection as a free prompt
---@param cut? boolean remove the prompt
return function(cut)
	local sel = selection.create()
	if not sel then
		return
	end
	task.schedule(prompt.coalesce({ sel.text, context.location() }), "write", {
		done = function(t, _, err)
			-- the agent writes to disk, not to buffers
			vim.cmd.checktime()
			if cut and not selection.is_empty(sel) then
				selection.cut(sel)
			end
			if err then
				vim.notify(err.message, vim.log.levels.ERROR)
			end
			t.close()
		end,
	}, { selection = sel })
end
