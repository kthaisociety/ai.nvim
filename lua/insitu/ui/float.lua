local M = {}

---Shows lines as markdown, row for row, so callers can decorate them
---@param lines string[]
---@param focus_id string
---@return integer? buf
---@return integer? win
function M.open(lines, focus_id)
	-- floating window with no text errors due to 0 width
	if vim.trim(table.concat(lines, "")) == "" then
		return
	end

	-- no syntax, the markdown syntax path drops blank lines and shifts rows
	local buf, win = vim.lsp.util.open_floating_preview(lines, nil, {
		max_width = 80,
		max_height = math.floor(vim.o.lines * 0.6),
		focusable = true,
		focus_id = focus_id, -- press the mapping again to jump inside
		wrap = true,
	})
	vim.bo[buf].filetype = "markdown"
	vim.treesitter.start(buf)
	vim.wo[win].conceallevel = 2
	return buf, win
end

return M
