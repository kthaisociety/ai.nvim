local context = require("insitu.prompt.context")
local prompt = require("insitu.prompt")
local selection = require("insitu.selection")
local task = require("insitu.task")
local templates = require("insitu.prompt.templates")

local TYPE = "replace"

---Streams agent's answer into selection, replacing it
return function()
	local sel = selection.create()
	if not sel then
		return
	end

	local finished = false

	task.schedule(
		prompt.coalesce({
			sel.text,
			templates.replace,
			context.location(),
		}),
		"read",
		{
			on_text = function(_, text, first)
				if selection.is_empty(sel) then
					return
				end
				if first then
					-- Clear prompt when response lands
					selection.write(sel, "")
				end
				selection.write(sel, text, true)
			end,
			done = function(t, stop_reason, err)
				finished = true
				-- a half written answer is no better than none, and after a
				-- delete there is nothing to restore
				local stopped = err or stop_reason == "cancelled"
				if stopped and not selection.is_empty(sel) then
					selection.write(sel, sel.text)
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
			-- a cancelled stream leaves no partial answer
			on_close = function()
				if not finished and sel.seq and not selection.is_empty(sel) then
					selection.write(sel, sel.text)
				end
			end,
		},
		{
			selection = sel,
			decoration = true,
			-- also closes when undo reverts the stream
			watch = true,
			body = { "Agent is rewriting the selection" },
			type = TYPE,
			prompt = sel.text,
		}
	)
end
