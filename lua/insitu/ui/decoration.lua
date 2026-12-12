local config = require("insitu.config")
local mark = require("insitu.selection.mark")
local spinner_frames = require("insitu.ui.spinner")
local text = require("insitu.ui.text")

local namespace = vim.api.nvim_create_namespace("insitu.decoration")

local SEPARATOR = " · "

-- how to read the rest of a body that does not fit its line
local MORE_HINT = " (<leader>ad for more)"

local SELECTION_HL = "Insitu_selection"
local STATUS_HL = "Insitu_status"
local BODY_HL = "Insitu_body"

local M = {}

---What the decoration draws. The task owns every field but body, which the
---operation owns
---@class insitu.decoration.State
---@field agent integer? the agent the task runs on
---@field op string? the operation the task carries out, i.e. explain
---@field status ("queued"|"running"|"done"|"cancelled")? where the task stands
---@field queue_pos integer? place in the agent's queue, while queued
---@field activity string? what the agent is doing right now, i.e. a tool call
---@field body string[]? lines the operation owns, i.e. a preview of the answer

---Where the task stands, when that is not plain to see: a running task has
---its spinner, and a task that has stopped spinning is done
---@param state insitu.decoration.State
---@return string? status nil unless the task waits in the queue, or was cancelled
local function status_text(state)
	-- a turn that stopped without an answer looks just like one that finished
	if state.status == "cancelled" then
		return "cancelled"
	end
	if state.status ~= "queued" then
		return nil
	end
	if (state.queue_pos or 1) <= 1 then
		return "next up"
	end
	-- the task at the front waits on the running turn, so the count includes it
	return ("waiting, %d ahead"):format(state.queue_pos)
end

---@param segments (string?)[] nil segments are dropped
---@return string
local function join(segments)
	return table.concat(
		vim.tbl_filter(function(segment)
			return segment ~= nil
		end, segments),
		SEPARATOR
	)
end

---The status line, cut down to the width. The agent goes first, then the
---operation: what the task is doing is what a glance needs most
---@param state insitu.decoration.State
---@param width integer
---@return string? line nil when there is nothing to say
local function status_line(state, width)
	local agent = state.agent and ("agent " .. state.agent)
	local op = state.op
	local status = status_text(state)
	local activity = state.activity and vim.trim(state.activity)
	if activity == "" then
		activity = nil
	end
	local tail = join({ status, activity })
	if tail == "" then
		tail = nil
	end
	-- widest first, each one drops the least useful segment left
	for _, segments in ipairs({
		{ agent, op, tail },
		{ op, tail },
		{ tail },
	}) do
		local line = join(segments)
		if vim.api.nvim_strwidth(line) <= width then
			return line ~= "" and line or nil
		end
	end
	if not activity then
		return text.truncate(tail or "", width)
	end
	-- only the activity has no bound on its length, so it takes the cut
	local fixed = status and (status .. SEPARATOR) or ""
	local left = width - vim.api.nvim_strwidth(fixed)
	if left < 2 then
		return text.truncate(tail or "", width)
	end
	return fixed .. text.truncate(activity, left)
end

---The body, wrapped to the lines it is allowed. The whole of it is a float
---away, so the last line says that there is more rather than going on
---@param body string[]? lines the operation wrote
---@param width integer
---@param max integer how many lines the body may take
---@return string[]? lines nil when the operation wrote nothing
local function body_lines(body, width, max)
	local written = vim.tbl_filter(function(line)
		return vim.trim(line) ~= ""
	end, body or {})
	if #written == 0 then
		return nil
	end
	local wrapped =
		text.wrap_to_lines(table.concat(written, "\n"), width, max + 1)
	local lines = vim.list_slice(wrapped, 1, max)
	if #wrapped <= max then
		return lines
	end
	local last = lines[#lines]
	if not config.get().hints then
		-- there is more to read, without saying how to get at it
		lines[#lines] = text.truncate(last .. " …", width)
		return lines
	end
	local room = width - vim.api.nvim_strwidth(MORE_HINT)
	-- a hint that leaves no room for the body itself says nothing
	lines[#lines] = room < 8 and text.truncate(last, width)
		or text.truncate(last, room) .. MORE_HINT
	return lines
end

---Highlights the selection, with a spinner before it
---@param selection insitu.Selection
---@param state_supplier fun(): insitu.decoration.State supplier of the state to draw next frame
---@return fun() release removes the spinner and the highlight
function M.highlight(selection, state_supplier)
	local buffer = selection.buffer
	-- the timer also moves the highlight to follow the selection
	local timer = vim.uv.new_timer()
	local id
	local header_id
	local tail_id
	local i = 1
	-- what the last frame drew, so an unchanged frame is not drawn again
	local drawn

	-- set_extmark with an id replaces all options, so pass all of them
	local function draw()
		local state = state_supplier() or {}
		local pos = mark.get(selection)
		if not pos then
			return
		end
		local spin = state.status == "running"
		if spin and config.get().animations then
			i = i % #spinner_frames + 1
		end
		local spinner = spin and spinner_frames[i] or ""
		---@type [string, string][]
		local lines = {}
		local width = text.text_area_width(buffer)
		local show_status = config.get().show_task_status
		-- the spinner leads the status line, and nothing indents the rest
		local lead = (show_status and spinner ~= "") and (spinner .. " ") or ""
		if show_status then
			local status =
				status_line(state, width - vim.api.nvim_strwidth(lead))
			if status then
				lines[1] = { lead .. status, STATUS_HL }
			end
		end
		-- the answer in short is the point of the decoration, so it is drawn
		-- whether or not the status line is
		local lead_body = #lines == 0 and lead or ""
		local body = body_lines(
			state.body,
			width - vim.api.nvim_strwidth(lead_body),
			config.get().task_body_lines
		)
		for n, line in ipairs(body or {}) do
			lines[#lines + 1] =
				{ (n == 1 and lead_body or "") .. line, BODY_HL }
		end
		-- with no status line to lead, the spinner sits around the selection,
		-- and the queue position has nowhere else to go
		local wrap
		if not show_status then
			wrap = state.status == "queued" and ("Q" .. (state.queue_pos or 1))
				or spinner
		elseif #lines == 0 then
			wrap = spinner
		end
		if wrap == "" then
			wrap = nil
		end
		local frame = table.concat({
			table.concat(
				vim.tbl_map(function(line)
					return line[1]
				end, lines),
				"\n"
			),
			wrap or spinner,
			pos[1],
			pos[2],
			pos[3].end_row,
			pos[3].end_col,
		}, "\0")
		if frame == drawn then
			return
		end
		drawn = frame
		id = vim.api.nvim_buf_set_extmark(buffer, namespace, pos[1], pos[2], {
			id = id,
			end_row = pos[3].end_row,
			end_col = pos[3].end_col,
			hl_group = SELECTION_HL,
			priority = 100,
			right_gravity = false,
			end_right_gravity = false,
			virt_text = { { wrap and (wrap .. " ") or "", STATUS_HL } },
			virt_text_pos = "inline",
		})
		if wrap then
			tail_id = vim.api.nvim_buf_set_extmark(
				buffer,
				namespace,
				pos[3].end_row,
				pos[3].end_col,
				{
					id = tail_id,
					virt_text = { { " " .. wrap, STATUS_HL } },
					virt_text_pos = "inline",
				}
			)
		elseif tail_id then
			pcall(vim.api.nvim_buf_del_extmark, buffer, namespace, tail_id)
			tail_id = nil
		end
		if #lines > 0 then
			-- virt_lines above the first line are hidden, so go below instead
			local above = pos[1] > 0
			local row = above and pos[1] or pos[3].end_row
			header_id =
				vim.api.nvim_buf_set_extmark(buffer, namespace, row, 0, {
					id = header_id,
					virt_lines = vim.tbl_map(function(line)
						return { line }
					end, lines),
					virt_lines_above = above,
				})
		elseif header_id then
			pcall(vim.api.nvim_buf_del_extmark, buffer, namespace, header_id)
			header_id = nil
		end
	end

	local released = false
	local function release()
		if released then
			return
		end
		released = true
		if timer then
			timer:stop()
			timer:close()
		end
		pcall(vim.api.nvim_buf_del_extmark, buffer, namespace, id)
		pcall(vim.api.nvim_buf_del_extmark, buffer, namespace, header_id)
		pcall(vim.api.nvim_buf_del_extmark, buffer, namespace, tail_id)
	end

	draw()
	if timer then
		timer:start(
			100,
			100,
			vim.schedule_wrap(function()
				-- a tick can already be queued when release runs
				if not released then
					draw()
				end
			end)
		)
	end
	return release
end

return M
