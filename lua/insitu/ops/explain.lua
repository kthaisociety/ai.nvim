local context = require("insitu.prompt.context")
local prompt = require("insitu.prompt")
local selection = require("insitu.selection")
local task = require("insitu.task")
local templates = require("insitu.prompt.templates")

local TYPE = "explain"

---Explains the selection in virtual lines. The full response is a <leader>ad
---away
return function()
	local sel = selection.create()
	if not sel then
		return
	end

	task.schedule(
		prompt.coalesce({
			sel.text,
			templates.explain,
			context.location(),
		}),
		"read",
		{
			on_text = function(t)
				if selection.is_empty(sel) then
					return
				end
				t.state.body = vim.split(t.response, "\r?\n")
			end,
			done = function(t, _, err)
				-- remove explanation if task fails
				if err then
					vim.notify(
						err.message,
						err.refused and vim.log.levels.INFO
							or vim.log.levels.ERROR
					)
					t.close()
				end
			end,
		},
		{
			selection = sel,
			decoration = true,
			-- remove the explanation when the underlying text goes
			watch = true,
			type = TYPE,
			prompt = sel.text,
		}
	)
end
