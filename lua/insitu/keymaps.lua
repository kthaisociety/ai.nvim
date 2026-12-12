local agent = require("insitu.agent")
local detail = require("insitu.ui.detail")
local state = require("insitu.agent.state")
local task = require("insitu.task")
local ops = require("insitu.ops")

local M = {}

function M.setup()
	vim.keymap.set({ "n", "x" }, "<leader>a", ops.ask, {
		desc = "(A)sk: Prompt an agent, using the cursor location as context",
	})

	vim.keymap.set({ "n", "x" }, "<C-c>", ops.close, {
		desc = "Close the task under the cursor",
	})

	vim.keymap.set({ "n" }, "<leader>ac", function()
		local id = vim.v.count > 0 and vim.v.count or state.get_selected()
		if id then
			ops.cancel(id)
		end
	end, {
		desc = "(A)gent (C)ancel: Cancel the agent's currently active task by agent id. Weaker than `close` because it does not close a ",
	})

	vim.keymap.set({ "n", "x" }, "<leader>an", function()
		agent.create_agent()
	end, { desc = "(A)gent (N)ew: Create an agent" })

	vim.keymap.set({ "n", "x" }, "<leader>ar", ops.replace, {
		desc = "(A)gent (R)eplace: Replace selection or current line with AI response",
	})

	vim.keymap.set({ "n", "x" }, "<leader>ai", function()
		ops.implement()
	end, {
		desc = "(A)gent (I)mplement: Use selection or current line as AI prompt",
	})

	vim.keymap.set({ "n", "x" }, "<leader>air", function()
		ops.implement(true)
	end, {
		desc = "(A)gent (I)mplement (R)eplace: Use selection or current line as AI prompt and cut the prompt",
	})

	vim.keymap.set({ "n" }, "<leader>as", function()
		local id = vim.v.count > 0 and vim.v.count or state.get_selected()
		if id then
			agent.select_agent(id)
		end
	end, { desc = "(A)gent (S)elect: select an agent by index" })

	vim.keymap.set({ "n" }, "<leader>aD", function()
		local id = vim.v.count > 0 and vim.v.count or state.get_selected()
		if id then
			agent.delete_agent(id)
		end
	end, { desc = "(A)gent (D)elete: delete an agent by index" })

	vim.keymap.set({ "n" }, "<leader>ad", function()
		local t = task.get_from_cursor()
		-- nothing to show without a task, so the mapping does nothing
		if t then
			detail.open(t)
		end
	end, {
		desc = "(A)gent (D)etails: full response of the task under the cursor. Again to focus it",
	})

	vim.keymap.set({ "n", "x" }, "<leader>ax", ops.explain, {
		desc = "(A)gent E(x)plain: Agent explains selection or current line in virtual text",
	})

	vim.keymap.set({ "n" }, "<leader>ah", ops.history, {
		-- TODO: Should be able to show other agent's history with vim.v.count
		desc = "(A)gent (H)istory: Show the selected agent's prompts and answers in a floating window. Again to focus it.",
	})
end

return M
