local agents = require("insitu.agent")
local decoration = require("insitu.ui.decoration")
local mark = require("insitu.selection.mark")
local queue = require("insitu.queue")
local registry = require("insitu.task.registry")
local selection_lib = require("insitu.selection")
local state = require("insitu.agent.state")

local M = {}

---@class insitu.Task
---@field selection insitu.Selection? Selection associated with task
---@field state insitu.decoration.State What the task shows about itself. The
---task owns every field but body, which the operation writes
---@field _agent insitu.Agent Private field of agent working on this task. Call cancel_agent to cancel (not agent.cancel)
---@field _agent_id integer Private field of the agent's id, the task queues on it
---@field _queue_node insitu.queue.Node<insitu.Task>? Set while the task waits for a busy agent
---@field _start fun() Prompts the agent, idempotent. Called when the agent frees up
---@field prompt string What the user asked
---@field location string File relative to the cwd and cursor line, i.e. lua/insitu/init.lua:12
---@field response string The answer so far, without narration before tool calls
---@field type string? Caller defined type to determine if this task belongs to caller
---@field detail fun(task: insitu.Task): string[] The long form of the answer, for a float
---@field cancel_agent fun() Cancels this task's agent. Safe to call more than once.
---@field close fun() Tears down selection and decoration. Safe to call twice

---@class insitu.task.Opts
---@field selection? insitu.Selection the turn can be cancelled from here, and the
---task takes it over: the mark is released by close, or right away when the
---task cannot be scheduled
---@field decoration? boolean draw the selection's decoration for as long as the
---task lives. Needs a selection
---@field watch? boolean close the task once the selection's text is deleted,
---or the write to it undone. Needs a selection
---@field body? string[] the decoration's first body lines, until the operation
---replaces them
---@field type? string caller defined type
---@field prompt? string what the user asked, defaults to text

---@class insitu.task.Error
---@field message string
---@field refused boolean? the task never ran: the agent was busy or gone, or
---the selection was taken. Nothing failed, so it is worth no more than a note

---@class insitu.task.TaskHandlers
---@field on_start? fun(task: insitu.Task) the turn is about to be sent, after any wait in the queue
---@field on_text? fun(task: insitu.Task, text: string, first: boolean) answer chunk, first is true when the answer starts or restarts after a tool call
---@field on_thought? fun(task: insitu.Task, text: string) reasoning chunk
---@field on_tool? fun(task: insitu.Task, tool: table) tool call started or updated
---@field done fun(task: insitu.Task, stop_reason: string?, err: insitu.task.Error?) turn finished
---@field detail? fun(task: insitu.Task): string[] the long form of the answer,
---shown in a float. Defaults to the whole response
---@field on_close? fun(task: insitu.Task) the task is closing, once. Runs while the
---selection is still there, so it can write to it, and whether or not the turn
---ever finished

-- the activity changes faster than it can be read, so one stays up at least
-- this long before the next replaces it
local ACTIVITY_DWELL = 600

--- Agent id -> Task queue
---@type table<integer, insitu.Queue<insitu.Task>>
local task_queues = {}

-- Agent id -> Running task
---@type table<integer, ai.Task>
local running_tasks = {}

--- Agent -> started tasks, oldest first. Weak so deleted agents are collected
---@type table<insitu.Agent, insitu.Task[]>
local histories = setmetatable({}, { __mode = "k" })

---@type fun(task: insitu.Task, old: string?, new: string?)[]
local subscribers = {}

---Register a callback to receive the status changes of every task
---@param callback fun(task: insitu.Task, old_status: string?, new_status: string?)
function M.subscribe(callback)
	subscribers[#subscribers + 1] = callback
end

---Moves the task to a status and notifies the subscribers
---@param task insitu.Task
---@param status "queued"|"running"|"done"|"cancelled"|"closed"
local function set_status(task, status)
	local old = task.state.status
	-- closed is the last word: the task is torn down, and a turn that answers
	-- afterwards does not bring it back
	if old == "closed" then
		return
	end
	task.state.status = status
	for _, subscriber in ipairs(subscribers) do
		subscriber(task, old, status)
	end
end

---@param q insitu.Queue<insitu.Task>
local function update_queue_positions(q)
	for i, task in q:iter() do
		task.state.queue_pos = i
	end
end

---@param task insitu.Task
local function enqueue_task(task)
	local q = task_queues[task._agent_id]
	if not q then
		q = queue.new()
		task_queues[task._agent_id] = q
	end
	task._queue_node = q:enqueue(task)
	update_queue_positions(q)
end

---@param agent_id integer
---@return insitu.Task? task next up
local function task_queue_pop(agent_id)
	local q = task_queues[agent_id]
	if not q then
		return nil
	end
	local task = q:pop()
	if task then
		task._queue_node = nil
		update_queue_positions(q)
	end
	return task
end

---@param agent_id integer
---@return insitu.Task? task The task whose turn is in flight, if any. A task
---that has answered but stays open is not the agent's active one
function M.get_active_task(agent_id)
	return running_tasks[agent_id]
end

---@param task insitu.Task
local function remove_task_from_queue(task)
	local q = task_queues[task._agent_id]
	if q and task._queue_node then
		q:remove(task._queue_node)
		task._queue_node = nil
		update_queue_positions(q)
	end
end

---Finds the overlapping selection marks in the selection and if any of them
---has an associated task returns false, otherwise true. A nil selection returns true
---@param selection insitu.Selection?
---@return boolean task_in_selection No task exists within the selection
local function can_start_task(selection)
	if not selection then
		return true
	end
	for _, mark_id in ipairs(mark.overlapping(selection)) do
		if registry.get(selection.buffer, mark_id) then
			return false
		end
	end
	return true
end

--- ACP tool kind -> what the agent is doing with it
local TOOL_VERBS = {
	read = "reading",
	edit = "editing",
	delete = "deleting",
	move = "moving",
	search = "searching",
	execute = "running",
	fetch = "fetching",
	think = "thinking",
}

-- without a file to name, this many words of the tool's title have to do
local ACTIVITY_WORDS = 3

---What the tool works on, in one word
---@param tool table ACP tool call update
---@param title string? the tool's title, first line only
---@return string?
local function tool_target(tool, title)
	if not title then
		return nil
	end
	-- a url names a site, a path names a file, a command names a program
	local host = title:match("https?://([^/%s]+)")
	if host then
		return host
	end
	local path = title:match("[%w_%-%.~/]*/[%w_%-%.]+")
	if path then
		return vim.fn.fnamemodify(path, ":t")
	end
	if tool.kind == "execute" then
		-- i.e. "Bash: nvim --headless -l spec.lua", or the command on its own
		local command = title:match("^%s*[%w_%-%s]+:%s*(.*)$") or title
		return command:match("%S+")
	end
	return nil
end

---What the agent is up to, in a couple of words. The titles the agents send
---are written for a window of their own and run to a whole line
---@param tool table ACP tool call update
---@return string?
local function tool_activity(tool)
	local title = tool.title and vim.split(vim.trim(tool.title), "\r?\n")[1]
	if title == "" then
		title = nil
	end
	local verb = TOOL_VERBS[tool.kind]
	if verb then
		local target = tool_target(tool, title)
		return target and (verb .. " " .. target) or verb
	end
	if not title then
		return nil
	end
	local words = {}
	for word in title:gmatch("%S+") do
		words[#words + 1] = word
		if #words == ACTIVITY_WORDS then
			break
		end
	end
	return table.concat(words, " ")
end

---Runs a prompt on the selected agent, or queues it when the agent is busy
---@param text string
---@param access insitu.Access
---@param handlers insitu.task.TaskHandlers
---@param opts insitu.task.Opts?
---@return insitu.Task? task
function M.schedule(text, access, handlers, opts)
	opts = opts or {}
	local selection = opts.selection
	local task = --[[@as insitu.Task]]
		{
			selection = selection,
			state = { op = opts.type, body = opts.body or {} },
			prompt = opts.prompt or text,
			location = ("%s:%d"):format(vim.fn.expand("%:."), vim.fn.line(".")),
			response = "",
			type = opts.type,
			detail = handlers.detail or function(t)
				return vim.split(t.response, "\n")
			end,
		}
	local agent
	-- a finished or rejected turn must not cancel the agent's next turn
	local finished = false
	-- the turn runs at most once, however often the queue offers the agent
	local started = false
	local release_decoration
	-- when the shown activity went up, and what is waiting to replace it
	local activity_at = 0
	local pending_activity
	local waiting_on_dwell = false

	---Shows what the agent is doing, slowly enough to be read. Clearing is
	---immediate: the task has moved on and the old text would be a lie
	---@param activity string?
	local function set_activity(activity)
		pending_activity = nil
		if activity == task.state.activity then
			return
		end
		if not activity then
			task.state.activity = nil
			return
		end
		local now = vim.uv.now()
		local waited = now - activity_at
		if waited >= ACTIVITY_DWELL then
			task.state.activity = activity
			activity_at = now
		elseif not waiting_on_dwell then
			-- whatever is pending once the current text has had its time wins
			waiting_on_dwell = true
			vim.defer_fn(function()
				waiting_on_dwell = false
				if pending_activity then
					task.state.activity = pending_activity
					pending_activity = nil
					activity_at = vim.uv.now()
				end
			end, ACTIVITY_DWELL - waited)
			pending_activity = activity
		else
			pending_activity = activity
		end
	end

	task.cancel_agent = function()
		-- a queued task never held the agent, cancelling it would stop the
		-- turn running for some other task
		if agent and started and not finished then
			agent.cancel()
		end
	end

	-- close runs twice on the cancel path: once from the caller, once from the
	-- cancelled turn's done, so tear down only on the first call
	local torn_down = false

	task.close = function()
		if not torn_down then
			torn_down = true
			-- on_close may still write to the selection, so it goes first
			if handlers.on_close then
				handlers.on_close(task)
			end
			if release_decoration then
				release_decoration()
			end
			if selection then
				selection_lib.release(selection)
			end
			registry.remove(task)
			-- a cancelled turn clears this itself, but it may never answer
			if running_tasks[task._agent_id] == task then
				running_tasks[task._agent_id] = nil
			end
			remove_task_from_queue(task)
			set_status(task, "closed")
		end
		task.cancel_agent()
	end

	local function reject(message)
		finished = true
		handlers.done(task, nil, { message = message, refused = true })
		-- no task owns the selection now, so nothing else would release it
		if selection then
			selection_lib.release(selection)
		end
	end

	if not can_start_task(selection) then
		reject("a task already exists within the selection")
		return nil
	end

	local agent_id = state.get_selected()
	agent = agent_id and agents.get_agent(agent_id)
	if not agent then
		reject("no agent selected")
		return nil
	end
	task._agent = agent
	task._agent_id = agent_id
	task.state.agent = agent_id

	local status = agent.status()
	-- a queued task only starts when a running one finishes, so waiting on an
	-- agent that is still coming up, or is gone, would wait forever
	if status ~= "idle" and status ~= "done" and status ~= "running" then
		reject("agent is " .. status)
		return nil
	end

	registry.add(task)

	if selection and opts.decoration then
		-- a queued task shows its place in the queue, so draw from here
		release_decoration = decoration.highlight(selection, function()
			return task.state
		end)
	end

	if selection and opts.watch then
		-- the task's own text is gone, so there is nothing left to answer.
		-- Watching from here covers a turn that finishes right away
		selection_lib.watch(selection, task.close)
	end

	task._start = function()
		if started then
			return
		end
		started = true
		remove_task_from_queue(task)
		running_tasks[task._agent_id] = task
		task.state.queue_pos = nil
		set_status(task, "running")
		histories[agent] = histories[agent] or {}
		table.insert(histories[agent], task)
		if handlers.on_start then
			handlers.on_start(task)
		end
		agent.prompt(
			text,
			access,
			vim.tbl_extend("force", handlers, {
				on_text = function(chunk, first)
					task.response = (first and "" or task.response) .. chunk
					-- the answer is running again, no tool or thought with it
					if first then
						set_activity(nil)
					end
					if handlers.on_text then
						handlers.on_text(task, chunk, first)
					end
				end,
				on_thought = function(chunk, ...)
					-- the reasoning is a wall of text, and it streams: saying
					-- that it is going on is all that fits on the line
					set_activity("thinking")
					if handlers.on_thought then
						handlers.on_thought(task, chunk, ...)
					end
				end,
				on_tool = function(tool, ...)
					set_activity(tool_activity(tool))
					if handlers.on_tool then
						handlers.on_tool(task, tool, ...)
					end
				end,
				done = function(stop_reason, err)
					finished = true
					set_activity(nil)
					-- the turn is over, so the task is no longer the agent's
					-- active one, open or not
					if running_tasks[task._agent_id] == task then
						running_tasks[task._agent_id] = nil
					end
					set_status(
						task,
						stop_reason == "cancelled" and "cancelled" or "done"
					)
					-- a handler that throws must not strand the queue, every
					-- finished turn hands the agent on
					local ok, handler_err = xpcall(
						handlers.done,
						debug.traceback,
						task,
						stop_reason,
						err
					)
					-- the agent is free now (e.g explain task still open but agent done)
					local next_task = task_queue_pop(task._agent_id)
					if next_task then
						next_task._start()
					end
					if not ok then
						vim.notify(tostring(handler_err), vim.log.levels.ERROR)
					end
				end,
			})
		)
	end

	if status == "running" then
		-- the agent is busy, the turn runs when it hands the agent over
		enqueue_task(task)
		set_status(task, "queued")
	else
		task._start()
	end

	return task
end

---@param agent insitu.Agent
---@return insitu.Task[] tasks The agent's started tasks, oldest first
function M.history(agent)
	return histories[agent] or {}
end

---@return insitu.Task? task The task of the outermost selection under the cursor
function M.get_from_cursor()
	local mark_id = mark.at_cursor()[1]
	if not mark_id then
		return nil
	end
	return registry.get(vim.api.nvim_get_current_buf(), mark_id)
end

return M
