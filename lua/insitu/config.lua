local M = {}

M.defaults = {
	harness = "opencode",
	model = "opencode/deepseek-v4.1-flash-free",
	effort = "high",
	animations = true,
	indicator_order = "created",
	show_task_status = true,
	task_body_lines = 1,
	hints = true,
	keymaps = true,
	commands = true,
}

-- config in use
local cfg = vim.deepcopy(M.defaults)

-- just overrides defaults for now
function M.setup(opts)
	cfg = vim.tbl_extend("force", M.defaults, opts or {})
	-- more than a few lines of an answer belong in the detail float
	cfg.task_body_lines = math.min(math.max(cfg.task_body_lines, 1), 4)
	return cfg
end

---Overrides an option for this session. A restart is back to the user's own
---@param key string
---@param value any
---@return any value
function M.set(key, value)
	cfg[key] = value
	return value
end

---@param key string a boolean option
---@return boolean value what it is now
function M.toggle(key)
	return M.set(key, not cfg[key])
end

function M.get()
	return cfg
end

return M
