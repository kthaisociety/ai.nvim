local context = require("insitu.prompt.context")
local prompt = require("insitu.prompt")
local selection = require("insitu.selection")
local task = require("insitu.task")
local templates = require("insitu.prompt.templates")

---Streams agent's answer into selection, replacing it
return function()
	local sel = selection.create()
	if not sel then
		return
	end

	---@type insitu.decoration.Opts
	local dec_ops = {
		virt_lines = { "Agent is rewriting the selection" },
		force_virt_lines = false,
		spin = true,
	}

	local finished = false

	local running = task.schedule(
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
			done = function(t, _, err)
				finished = true
				-- after a delete the error is the cancel, nothing to restore
				if err and not selection.is_empty(sel) then
					selection.write(sel, sel.text)
					vim.notify(err.message, vim.log.levels.ERROR)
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
		{ selection = sel, decoration = dec_ops, prompt = sel.text }
	)

	if not running then
		return
	end

	-- also fires when undo reverts the stream
	selection.watch(sel, function()
		running.close()
	end)
end
