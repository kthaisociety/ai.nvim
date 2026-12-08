local agents = require("insitu.agent")
local float = require("insitu.ui.float")
local state = require("insitu.agent.state")
local task = require("insitu.task")

local namespace = vim.api.nvim_create_namespace("insitu.history")

---Opens the selected agent's prompts and answers in a float. Again focuses it
return function()
	local agent = agents.get_agent(state.get_selected())
	if not agent then
		return vim.notify("no agent selected", vim.log.levels.ERROR)
	end

	local lines = {}
	local prompt_rows = {}
	local answer_ranges = {}
	local latest -- first row of the last prompt, 1-based
	for _, t in ipairs(task.history(agent)) do
		latest = #lines + 1
		local prompt = ("%s [%s]"):format(vim.trim(t.prompt), t.location)
		for _, line in ipairs(vim.split(prompt, "\n")) do
			lines[#lines + 1] = line
			prompt_rows[#prompt_rows + 1] = #lines - 1
		end
		lines[#lines + 1] = ""
		local first = #lines
		vim.list_extend(lines, vim.split(vim.trim(t.response), "\n"))
		answer_ranges[#answer_ranges + 1] = { first, 0, #lines, 0 }
		lines[#lines + 1] = ""
	end

	local buf, win = float.open(lines, "history")
	-- focusing an open float returns its buffer, already decorated and scrolled
	if
		not buf
		or next(vim.api.nvim_buf_get_extmarks(buf, namespace, 0, -1, {}))
	then
		return
	end
	for _, row in ipairs(prompt_rows) do
		vim.api.nvim_buf_set_extmark(buf, namespace, row, 0, {
			line_hl_group = "Insitu_history_prompt",
		})
	end
	-- prompts show as typed, markdown would conceal their brackets
	vim.treesitter.get_parser(buf):set_included_regions({ answer_ranges })

	vim.api.nvim_win_call(win, function()
		-- show the end, and the last prompt at the top only if it is cut off
		vim.cmd("normal! G")
		local top = vim.fn.line("w0")
		vim.api.nvim_win_set_cursor(0, { latest, 0 })
		if latest < top then
			vim.cmd("normal! zt")
		end
	end)
end
