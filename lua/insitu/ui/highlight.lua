--defines the colors the icon and the decoration use.

local M = {}

---@param color integer 0xRRGGBB
---@return integer r, integer g, integer b
local function channels(color)
	return math.floor(color / 0x10000) % 0x100,
		math.floor(color / 0x100) % 0x100,
		color % 0x100
end

---Mixes two colors, so the result follows whatever the theme set
---@param color integer 0xRRGGBB
---@param onto integer 0xRRGGBB
---@param ratio number how much of color is left, 0 to 1
---@return integer color 0xRRGGBB
local function mix(color, onto, ratio)
	local r1, g1, b1 = channels(color)
	local r2, g2, b2 = channels(onto)
	local function blend(a, b)
		return math.floor(a * ratio + b * (1 - ratio) + 0.5)
	end
	return blend(r1, r2) * 0x10000 + blend(g1, g2) * 0x100 + blend(b1, b2)
end

---@param name string
---@return vim.api.keyset.hl_info
local function get(name)
	return vim.api.nvim_get_hl(0, { name = name, link = false })
end

--only apply if user has not personal configuration
function M.setup()
	vim.api.nvim_set_hl(0, "Insitu_initializing", {
		default = true,
		link = "Comment",
	})

	vim.api.nvim_set_hl(0, "Insitu_idle", {
		default = true,
		link = "DiagnosticHint",
	})

	vim.api.nvim_set_hl(0, "Insitu_running", {
		default = true,
		link = "DiagnosticOk",
	})

	vim.api.nvim_set_hl(0, "Insitu_done", {
		default = true,
		link = "DiagnosticWarn",
	})

	-- layered over the state color
	vim.api.nvim_set_hl(0, "Insitu_selected", {
		default = true,
		reverse = true,
	})

	vim.api.nvim_set_hl(0, "Insitu_history_prompt", {
		default = true,
		link = "CursorLine",
	})

	-- the selection is a backdrop to text the user still reads, so it stays
	-- faint: the theme's visual background, faded into the normal background
	local visual = get("Visual").bg
	local normal = get("Normal").bg
	if visual and normal then
		vim.api.nvim_set_hl(0, "Insitu_selection", {
			default = true,
			bg = mix(visual, normal, 0.4),
		})
	else
		-- a theme without true colors: the faintest background it defines
		vim.api.nvim_set_hl(0, "Insitu_selection", {
			default = true,
			link = "CursorLine",
		})
	end

	-- the status is the one thing worth catching the eye
	vim.api.nvim_set_hl(0, "Insitu_status", {
		default = true,
		fg = get("DiagnosticInfo").fg,
		bold = true,
	})

	vim.api.nvim_set_hl(0, "Insitu_body", {
		default = true,
		link = "Comment",
	})
end

return M
