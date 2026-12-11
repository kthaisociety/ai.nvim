--makes the indicator listen to status, selection and resizes.

local highlight = require("insitu.ui.highlight")
local indicator = require("insitu.ui.indicator")
local state = require("insitu.agent.state")

local M = {}

function M.setup()
	highlight.setup()

	-- the selection's color is mixed from the theme's own, so mix it again
	vim.api.nvim_create_autocmd("ColorScheme", { callback = highlight.setup })

	state.subscribe(indicator.render)
	state.subscribe_select(indicator.redraw)

	-- float positions are fixed offsets, so recompute them for the new size
	vim.api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
		callback = indicator.redraw,
	})
end

return M
