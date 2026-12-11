local context = require("insitu.prompt.context")
local prompt = require("insitu.prompt")
local selection = require("insitu.selection")
local task = require("insitu.task")
local templates = require("insitu.prompt.templates")

local TYPE = "implement"

---Carries out the selection as an instruction, editing files directly
---@param cut? boolean remove the prompt
return function(cut)
	local sel = selection.create()
	if not sel then
		return
	end
	task.schedule(
		prompt.coalesce({ sel.text, templates.implement, context.location() }),
		"write",
		{
			on_start = function()
				-- the agent edits the file on disk
				if vim.api.nvim_buf_is_valid(sel.buffer) then
					vim.api.nvim_buf_call(sel.buffer, function()
						vim.cmd("silent! update")
					end)
				end
			end,
			done = function(t, stop_reason, err)
				-- the agent writes to disk, not to buffers
				vim.cmd.checktime()
				-- a stopped turn never carried the prompt out
				local stopped = err or stop_reason == "cancelled"
				if cut and not stopped and not selection.is_empty(sel) then
					selection.cut(sel)
				end
				if err then
					vim.notify(
						err.message,
						err.refused and vim.log.levels.INFO
							or vim.log.levels.ERROR
					)
				end
				t.close()
			end,
		},
		{ selection = sel, type = TYPE, prompt = sel.text }
	)
end
