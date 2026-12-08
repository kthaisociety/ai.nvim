local context = require("insitu.prompt.context")
local prompt = require("insitu.prompt")
local selection = require("insitu.selection")
local task = require("insitu.task")

---Asks for a prompt on the command line, with the cursor location as context
return function()
	if selection.in_float() then
		return
	end
	-- leave visual mode so the prompt does not inherit the range
	vim.cmd("normal! \27")
	local text = vim.fn.input(": ")
	-- input leaves the typed text on the command line
	vim.cmd("echo '' | redraw")
	if vim.trim(text) == "" then
		return
	end

	task.schedule(prompt.coalesce({ context.location(), text }), "write", {
		done = function(t, _, err)
			if err then
				vim.notify(err.message, vim.log.levels.ERROR)
			end
			t.close()
		end,
	}, { prompt = text })
end
