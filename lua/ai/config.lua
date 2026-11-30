local M = {}

M.defaults = {
	harness = "opencode",
	model = "opencode/deepseek-v4.1-flash-free",
	effort = "high",
	animations = true,
	indicator_order = "created",
	decoration_virt_lines = false,
	hints = false,
	keymaps = true,
}

-- config in use
local cfg = vim.deepcopy(M.defaults)

-- just overrides defaults for now
function M.setup(opts)
	cfg = vim.tbl_extend("force", M.defaults, opts or {})
	return cfg
end

function M.get()
	return cfg
end

return M
