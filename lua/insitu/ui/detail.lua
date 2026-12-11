local float = require("insitu.ui.float")
local task = require("insitu.task")
local text = require("insitu.ui.text")

local FOCUS_ID = "insitu.detail"

--- Task -> its open float. Weak so closed tasks are collected
---@type table<insitu.Task, integer>
local floats = setmetatable({}, { __mode = "k" })

-- the float outlives the task's own decoration, so it is closed from here
task.subscribe(function(t, _, status)
	if status ~= "closed" then
		return
	end
	local win = floats[t]
	if win and vim.api.nvim_win_is_valid(win) then
		vim.api.nvim_win_close(win, true)
	end
	floats[t] = nil
end)

local M = {}

---Shows the task's full answer in a float. Again focuses it
---@param t insitu.Task
function M.open(t)
	-- the lines are wrapped here, not by the window, so j and k walk the text
	local lines = text.wrap_lines(t.detail(t), float.MAX_WIDTH)
	local _, win = float.open(lines, FOCUS_ID, false)
	if win then
		floats[t] = win
	end
end

return M
