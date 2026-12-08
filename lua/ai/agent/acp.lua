local rpc = require("ai.agent.rpc")

local M = {}

---@alias ai.Access "read"|"write"

-- tool kinds a read turn must not run
local WRITE_KINDS = {
	edit = true,
	delete = true,
	move = true,
	execute = true,
	switch_mode = true,
}

---@class ai.acp.Opts
---@field cmd string[] command to start the process (i.e. `opencode acp`)
---@field env? table<string, string> extra process environment
---@field model? string i.e. opencode/big-pickle
---@field effort? string i.e. high
---@field modes table<ai.Access, string> agent mode id per access
---@field system string appended to the system prompt if the agent supports it

---@param opts ai.acp.Opts
---@param ready_cb fun(agent: table?, err: table?) called when the session is ready
---@param exit_cb? fun(code: integer, signal: integer) called after the process ends
---@param on_status fun(status: string) called on every status change
function M.init(opts, ready_cb, exit_cb, on_status)
	local client
	local session_id
	local config_ids = {} -- config option id per category
	local has_modes -- legacy session/set_mode fallback
	local current -- handlers of the running turn
	local access -- access of the running turn
	local chunk_count = 0 -- keep track of the number or chunks
	local status -- initializing, idle, running, done, dead

	---@class ai.HistoryChunk
	---@field role "user"|"agent"|"thought"|"tool"
	---@field text string

	---@type ai.HistoryChunk[]
	local history = {}

	local function record(role, text)
		history[#history + 1] = { role = role, text = text }
	end

	local function set_status(new)
		if new ~= status then
			status = new
			on_status(new)
		end
	end
	set_status("initializing")

	local function emit(name, ...)
		local handler = current and current[name]
		if handler then
			handler(...)
		end
	end

	local function on_update(update)
		local kind = update.sessionUpdate
		local content = update.content
		local is_text = content and content.type == "text"
		-- an empty first chunk would clear the answer with nothing to show
		if kind == "agent_message_chunk" and is_text and content.text ~= "" then
			chunk_count = chunk_count + 1
			record("agent", content.text)
			emit("on_text", content.text, chunk_count == 1)
		elseif kind == "agent_thought_chunk" and is_text then
			record("thought", content.text)
			emit("on_thought", content.text)
		elseif kind == "tool_call" or kind == "tool_call_update" then
			if kind == "tool_call" then
				-- text before a tool call is narration, the answer comes after
				chunk_count = 0
				record("tool", update.title)
			end
			emit("on_tool", update)
		end
	end

	local function on_msg(method, params)
		if method == "session/update" then
			on_update(params.update)
		elseif method == "session/request_permission" then
			-- rpc replies synchronously, so the user is never asked
			local want = access == "read"
					and WRITE_KINDS[params.toolCall.kind]
					and "reject_once"
				or "allow_once"
			for _, option in ipairs(params.options) do
				if option.kind == want then
					return {
						outcome = {
							outcome = "selected",
							optionId = option.optionId,
						},
					}
				end
			end
			return { outcome = { outcome = "cancelled" } }
		end
	end

	-- options come and go with the model, i.e. effort
	local function index_config(options)
		config_ids = {}
		for _, option in ipairs(options) do
			if option.category then
				config_ids[option.category] = option.id
			end
		end
	end

	---@param category string config option category (i.e. model, mode)
	---@param value string? nil keeps the agent's choice
	local function set_config(category, value, done)
		local function reply(res, err)
			if res and res.configOptions then
				index_config(res.configOptions)
			end
			done(err)
		end
		if not value then
			done()
		elseif config_ids[category] then
			client.request("session/set_config_option", {
				sessionId = session_id,
				configId = config_ids[category],
				value = value,
			}, reply)
		elseif category == "mode" and has_modes then
			client.request(
				"session/set_mode",
				{ sessionId = session_id, modeId = value },
				reply
			)
		else
			done({ message = "agent has no " .. category .. " option" })
		end
	end

	local function finish_turn()
		current = nil
		if status ~= "dead" then
			set_status("done")
		end
	end

	local function fail(err)
		set_status("dead")
		current = nil
		client.stop()
		ready_cb(nil, err)
	end

	---@class ai.PromptHandlers
	---@field on_text? fun(text: string, first: boolean) answer chunk, first is true when the answer starts or restarts after a tool call
	---@field on_thought? fun(text: string) reasoning chunk
	---@field on_tool? fun(tool: table) tool call started or updated
	---@field done fun(stop_reason: string?, err: table?) turn finished

	---@param text string
	---@param turn_access ai.Access
	---@param handlers ai.PromptHandlers
	local function prompt(text, turn_access, handlers)
		if status == "running" then
			return handlers.done(nil, { message = "prompt already running" })
		end
		if status ~= "idle" and status ~= "done" then
			return handlers.done(nil, { message = "agent is " .. status })
		end
		set_status("running")
		current = handlers
		access = turn_access
		chunk_count = 0
		set_config("mode", opts.modes[turn_access], function(mode_err)
			if mode_err then
				finish_turn()
				return handlers.done(nil, mode_err)
			end
			record("user", text)
			client.request("session/prompt", {
				sessionId = session_id,
				prompt = { { type = "text", text = text } },
			}, function(res, err)
				finish_turn()
				handlers.done(res and res.stopReason, err)
			end)
		end)
	end

	-- stream cancellation
	local function cancel()
		client.notify("session/cancel", { sessionId = session_id })
	end

	-- stop process
	local function stop()
		set_status("dead")
		current = nil
		client.stop()
	end

	-- get status
	local function get_status()
		return status
	end

	---@class ai.Agent
	---@field prompt fun(text: string, access: ai.Access, handlers: ai.PromptHandlers)
	---@field cancel fun() stop the current stream
	---@field stop fun() shut the agent process down
	---@field status fun(): "initializing"|"idle"|"running"|"done"|"dead"
	---@field history ai.HistoryChunk[] the session so far, the running turn included

	---@type ai.Agent
	local agent = {
		prompt = prompt,
		cancel = cancel,
		stop = stop,
		status = get_status,
		history = history,
	}

	client = rpc.init(opts.cmd, opts.env, on_msg, function(code, signal)
		set_status("dead")
		current = nil
		if exit_cb then
			exit_cb(code, signal)
		end
	end)

	-- ACP initialization handshake + session start
	client.request(
		"initialize",
		{ protocolVersion = 1, clientCapabilities = vim.empty_dict() },
		function(capabilities, err)
			if err then
				return fail(err)
			end
			client.request("session/new", {
				cwd = vim.fn.getcwd(),
				mcpServers = {},
				systemPrompt = vim.tbl_get(
					capabilities,
					"agentCapabilities",
					"sessionCapabilities",
					"systemPrompt"
				) and {
					mode = "append",
					content = { { type = "text", text = opts.system } },
				} or nil,
			}, function(res, session_err)
				if session_err then
					return fail(session_err)
				end
				session_id = res.sessionId
				index_config(res.configOptions or {})
				has_modes = res.modes ~= nil
				agent.capabilities = capabilities
				set_config("model", opts.model, function(model_err)
					if model_err then
						return fail(model_err)
					end
					set_config(
						"thought_level",
						opts.effort,
						function(effort_err)
							if effort_err then
								return fail(effort_err)
							end
							set_status("idle")
							ready_cb(agent)
						end
					)
				end)
			end)
		end
	)

	return agent
end

return M
