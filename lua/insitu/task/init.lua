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
---@field decoration_opts insitu.decoration.Opts? Options the decoration draws next frame
---@field _agent insitu.Agent Private field of agent working on this task. Call cancel_agent to cancel (not agent.cancel)
---@field _agent_id integer Private field of the agent's id, the task queues on it
---@field _queue_node insitu.queue.Node<insitu.Task>? Set while the task waits for a busy agent
---@field _start fun() Prompts the agent, idempotent. Called when the agent frees up
---@field prompt string What the user asked
---@field location string File relative to the cwd and cursor line, i.e. lua/insitu/init.lua:12
---@field response string The answer so far, without narration before tool calls
---@field type string? Caller defined type to determine if this task belongs to caller
---@field cancel_agent fun() Cancels this task's agent. Safe to call more than once.
---@field close fun() Tears down selection and decoration. Safe to call twice

---@class insitu.task.Opts
---@field selection? insitu.Selection the turn can be cancelled from here, and the
---task takes it over: the mark is released by close, or right away when the
---task cannot be scheduled
---@field decoration? insitu.decoration.Opts drawn for as long as the task lives
---@field type? string caller defined type
---@field prompt? string what the user asked, defaults to text

---@class insitu.task.TaskHandlers
---@field on_start? fun(task: insitu.Task) the turn is about to be sent, after any wait in the queue
---@field on_text? fun(task: insitu.Task, text: string, first: boolean) answer chunk, first is true when the answer starts or restarts after a tool call
---@field on_thought? fun(task: insitu.Task, text: string) reasoning chunk
---@field on_tool? fun(task: insitu.Task, tool: table) tool call started or updated
---@field done fun(task: insitu.Task, stop_reason: string?, err: table?) turn finished
---@field on_close? fun(task: insitu.Task) the task is closing, once. Runs while the
---selection is still there, so it can write to it, and whether or not the turn
---ever finished

--- Agent id -> Task queue
---@type table<integer, insitu.Queue<insitu.Task>>
local task_queues = {}

-- Agent id -> Running task
---@type table<integer, ai.Task>
local running_tasks = {}

--- Agent -> started tasks, oldest first. Weak so deleted agents are collected
---@type table<insitu.Agent, insitu.Task[]>
local histories = setmetatable({}, { __mode = "k" })

---@param q insitu.Queue<insitu.Task>
local function update_queue_pos_virt_lines(q)
	for i, task in q:iter() do
		if task.decoration_opts then
			local text
			if i == 1 then
				text = "Next up for agent " .. task._agent_id
			else
				-- the task at the front waits on the running turn, so the
				-- count includes it
				text = ("Waiting on agent %d, %d tasks ahead"):format(
					task._agent_id,
					i
				)
			end
			task.decoration_opts.virt_lines = { text }
			-- a waiting task is not working, so it does not spin
			task.decoration_opts.spin = false
		end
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
	update_queue_pos_virt_lines(q)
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
		update_queue_pos_virt_lines(q)
	end
	return task
end

---@param agent_id integer
---@return insitu.Task? task Running task
function M.get_active_task(agent_id)
	return running_tasks[agent_id]
end

---@param task insitu.Task
---@param task insitu.Task
local function remove_task_from_queue(task)
	local q = task_queues[task._agent_id]
	if q and task._queue_node then
		q:remove(task._queue_node)
		task._queue_node = nil
		update_queue_pos_virt_lines(q)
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

---Runs a prompt on the selected agent, or queues it when the agent is busy
---@param text string
---@param access insitu.Access
---@param handlers insitu.task.TaskHandlers
---@param opts insitu.task.Opts?
---@return insitu.Task? task
function M.schedule(text, access, handlers, opts)
	opts = opts or {}
	local selection = opts.selection
	local decoration_opts = opts.decoration
	local task = --[[@as insitu.Task]]
	{
		selection = selection,
		decoration_opts = decoration_opts,
		prompt = opts.prompt or text,
		location = ("%s:%d"):format(vim.fn.expand("%:."), vim.fn.line(".")),
		response = "",
		type = opts.type,
	}
	local agent
	-- a finished or rejected turn must not cancel the agent's next turn
	local finished = false
	-- the turn runs at most once, however often the queue offers the agent
	local started = false
	-- the queue text replaces the caller's lines while the task waits
	local queued = false
	local original_virt_lines = decoration_opts and decoration_opts.virt_lines
	local original_spin = decoration_opts and decoration_opts.spin
	local release_decoration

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
			if running_tasks[task._agent_id] then
				running_tasks[task._agent_id] = nil
			end
			remove_task_from_queue(task)
		end
		task.cancel_agent()
	end

	local function reject(message)
		finished = true
		handlers.done(task, nil, { message = message })
		-- no task owns the selection now, so nothing else would release it
		if selection then
			selection_lib.release(selection)
		end
	end

	if not can_start_task(selection) then
		reject("a task already exist within selection")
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

	local status = agent.status()
	-- a queued task only starts when a running one finishes, so waiting on an
	-- agent that is still coming up, or is gone, would wait forever
	if status ~= "idle" and status ~= "done" and status ~= "running" then
		reject("agent is " .. status)
		return nil
	end

	registry.add(task)

	if selection and decoration_opts then
		-- a queued task shows its place in the queue, so draw from here
		release_decoration = decoration.highlight(selection, function()
			return task.decoration_opts
		end)
	end

	task._start = function()
		if started then
			return
		end
		started = true
		remove_task_from_queue(task)
		running_tasks[task._agent_id] = task
		if queued and task.decoration_opts then
			-- the position text is stale the moment the turn starts
			task.decoration_opts.virt_lines = original_virt_lines or {}
			task.decoration_opts.spin = original_spin or false
		end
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
					if handlers.on_text then
						handlers.on_text(task, chunk, first)
					end
				end,
				on_thought = function(...)
					if handlers.on_thought then
						handlers.on_thought(task, ...)
					end
				end,
				on_tool = function(...)
					if handlers.on_tool then
						handlers.on_tool(task, ...)
					end
				end,
				done = function(...)
					finished = true
					-- a handler that throws must not strand the queue, every
					-- finished turn hands the agent on
					local ok, err =
						xpcall(handlers.done, debug.traceback, task, ...)
					-- the agent is free now (e.g explain task still open but agent done)
					local next_task = task_queue_pop(task._agent_id)
					if next_task then
						next_task._start()
					end
					if not ok then
						vim.notify(tostring(err), vim.log.levels.ERROR)
					end
				end,
			})
		)
	end

	if status == "running" then
		-- the agent is busy, the turn runs when it hands the agent over
		queued = true
		enqueue_task(task)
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
