local config = require("insitu.config")
local context = require("insitu.prompt.context")
local prompt = require("insitu.prompt")
local selection = require("insitu.selection")
local task = require("insitu.task")
local templates = require("insitu.prompt.templates")
local text = require("insitu.ui.text")

local TYPE = "explain"
local PREVIEW_LINES = 4

---Explains the selection in virtual lines. The full response is a <leader>ad
---away
return function()
	-- a second explanation of the same text would only be refused
	local existing = task.get_from_cursor()
	if existing and existing.type == TYPE then
		return
	end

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

				local width = text.text_area_width(sel.buffer)
				local lines =
					text.wrap_to_lines(t.response, width, PREVIEW_LINES)
				if #lines == PREVIEW_LINES and config.get().hints then
					table.insert(
						lines,
						"See full response by pressing <leader>ad"
					)
				end
				t.state.body = lines
			end,
			done = function(t, _, err)
				-- remove explanation if task fails
				if err then
					vim.notify(err.message, vim.log.levels.ERROR)
					t.close()
				end
			end,
		},
		{
			selection = sel,
			decoration = true,
			-- remove the explanation when the underlying text goes
			watch = true,
			body = { "Agent is explaining selection" },
			type = TYPE,
			prompt = sel.text,
		}
	)
end
