local config = require("insitu.config")
local context = require("insitu.prompt.context")
local float = require("insitu.ui.float")
local prompt = require("insitu.prompt")
local selection = require("insitu.selection")
local task = require("insitu.task")
local templates = require("insitu.prompt.templates")
local text = require("insitu.ui.text")

local TYPE = "explain"
local PREVIEW_LINES = 4

---Task -> its full response float
local floats = setmetatable({}, { __mode = "k" })

---Explains the selection in virtual lines. On an existing explanation,
---opens the full response in a floating window
return function()
	local existing = task.get_from_cursor()
	if existing and existing.type == TYPE then
		local _, win = float.open(vim.split(existing.response, "\n"), TYPE)
		floats[existing] = win
		return
	end

	local sel = selection.create()
	if not sel then
		return
	end

	---@type insitu.decoration.Opts
	local dec_ops = {
		-- show only if virtual lines are enabled
		virt_lines = config.get().decoration_virt_lines and {
			"Agent is explaining selection",
		} or {},
		force_virt_lines = true,
		spin = true,
	}

	local running = task.schedule(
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
						"See full response by pressing <leader>ax again"
					)
				end
				dec_ops.virt_lines = lines
			end,
			done = function(t, _, err)
				dec_ops.spin = false
				-- remove explanation if task fails
				if err then
					vim.notify(err.message, vim.log.levels.ERROR)
					t.close()
				end
			end,
			on_close = function(t)
				local win = floats[t]
				if win and vim.api.nvim_win_is_valid(win) then
					vim.api.nvim_win_close(win, true)
				end
			end,
		},
		{
			selection = sel,
			decoration = dec_ops,
			type = TYPE,
			prompt = sel.text,
		}
	)

	if not running then
		return
	end

	-- remove explanation when underlying text goes
	selection.watch(sel, function()
		running.close()
	end)
end
