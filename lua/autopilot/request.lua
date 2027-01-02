local overlap = require("autopilot.overlap")
local M = {}
local emit = require("autopilot.events").emit
local context = require("autopilot.context")
local api = vim.api
local config = require("autopilot.config")
local get_key, keys = config.get_key, config.keys
local file_policy
local new_render = require("autopilot.render")
local render
local runtime
local opts, current, last_error
local serial = 0
local timing
local engine = require("autopilot.engine")
local local_enabled

-- Resolve all consumers of one editor snapshot, including empty and failed
-- requests. Keep the final suffix until the snapshot becomes stale.
local function publish(s, text)
	s.done, s.result = true, text
	local listeners = s.listeners
	s.listeners = nil
	for callback in pairs(listeners or {}) do
		callback(text)
	end
end

local function warn(message)
	if message ~= last_error then
		last_error = message
		vim.notify("autopilot: " .. message, vim.log.levels.WARN)
	end
end

local function finish_request(s, outcome)
	if s and s.pending then
		s.pending = false
		emit(s, "Request" .. outcome)
	end
end

local function clear(replacing)
	if current then
		render.stop_timer(current)
		if current.pending then
			engine.cancel(current.id)
		end
		finish_request(current, "Cancelled")
		if current.text and not replacing then
			emit(current, "SuggestionDismissed")
		end
		render.clear(current)
		local old = current
		current = nil
		publish(old)
	end
end

function M.dismiss()
	clear(false)
end

local function eligible()
	return opts
		and runtime.enabled
		and vim.fn.mode() == "i"
		and vim.bo.buftype == ""
		and vim.bo.modifiable
		and not vim.bo.readonly
		and not vim.b.autopilot_disable
		and not vim.tbl_contains(opts.exclude, vim.bo.filetype)
end

local function same_editor(s)
	return s
		and current == s
		and eligible()
		and api.nvim_get_current_win() == s.win
		and api.nvim_get_current_buf() == s.buf
		and api.nvim_buf_get_name(s.buf) == s.path
		and vim.bo[s.buf].filetype == s.filetype
end

local function valid(s)
	return same_editor(s)
		and api.nvim_buf_get_changedtick(s.buf) == s.tick
		and vim.deep_equal(api.nvim_win_get_cursor(0), s.pos)
end

local function select_choice(s, index)
	s.index = index
	s.available = s.choices[index].text
	s.metadata = s.choices[index].metadata
	render.show(s, s.available)
end

local function restart()
	M.dismiss()
	M.schedule()
end

-- Only advance past a single insertion at the old cursor. A move, replacement
-- or change to the suffix (including autopairs) invalidates the prediction.
local function try_reuse(s)
	if not same_editor(s) or not (s.available or s.consumed) or not render.can_render() then
		return false
	end
	local pos = api.nvim_win_get_cursor(0)
	local tick = api.nvim_buf_get_changedtick(s.buf)
	local col = s.pos[2]
	if tick ~= s.tick + 1 or pos[1] ~= s.pos[1] or pos[2] <= col then
		return false
	end
	local line = api.nvim_get_current_line()
	if line:sub(1, col) .. line:sub(pos[2] + 1) ~= s.line then
		return false
	end
	local typed = line:sub(col + 1, pos[2])
	local available = s.available or ""
	local ahead = #typed > #available
	if ahead then
		if not s.pending or opts.completion_reuse ~= "optimistic" or not vim.startswith(typed, available) then
			return false
		end
	elseif not vim.startswith(available, typed) then
		return false
	end

	render.stop_timer(s)
	render.clear(s)
	s.mark, s.text, s.revealing = nil, nil, false
	s.pos, s.tick, s.line = pos, tick, line
	s.choices, s.index = nil, nil
	if s.remaining_edit then
		s.remaining_edit.offset = math.max(0, s.remaining_edit.offset - #typed)
	end
	local rest = available:sub(#typed + 1)
	s.available = rest ~= "" and rest or nil
	if s.available then
		render.show(s, rest)
	end
	if s.pending then
		s.consumed = (s.consumed or "") .. typed
		if ahead and not s.catchup then
			local timer
			timer = vim.defer_fn(function()
				if current == s and s.catchup == timer then
					restart()
				end
			end, 150)
			s.catchup = timer
		end
	else
		s.result = s.available
	end
	-- Completion adapters listening at the old cursor must not receive the new suffix.
	local listeners = s.listeners
	s.listeners = nil
	for callback in pairs(listeners or {}) do
		callback()
	end
	return true
end

local function receive(line)
	local ok, r = pcall(vim.json.decode, line)
	local s = current
	if not ok or type(r) ~= "table" or not s or r.id ~= s.id or not s.pending then
		return
	end
	if not valid(s) and not try_reuse(s) then
		M.dismiss()
		return
	end
	-- Stream updates are cumulative, including the characters already typed.
	if s.consumed and not r.error then
		if not vim.startswith(r.text, s.consumed) then
			if s.catchup and r.partial and vim.startswith(s.consumed, r.text) then
				return
			end
			restart()
			return
		end
		s.catchup = nil
		r.text = r.text:sub(#s.consumed + 1)
		if r.text == "" and r.partial then
			return
		end
	end
	if r.error or r.text == "" or r.partial ~= true then
		finish_request(s, r.error and "Failed" or "Finished")
	end
	if not s.first_ms and not r.error and r.text and r.text ~= "" then
		s.first_ms = math.floor((vim.uv.hrtime() - s.started) / 1e6)
	end
	if not s.pending and not r.error then
		runtime.last = {
			provider = s.route.provider,
			model = s.route.model,
			mode = s.route.mode or "auto",
			actual = r.mode,
			support = r.fim_supported,
			first_ms = s.first_ms,
			ms = math.floor((vim.uv.hrtime() - s.started) / 1e6),
		}
	end
	if not s.available then
		render.stop_timer(s)
	end
	render.hide_spinner(s)
	if r.error or r.text == "" then
		if s.choices and #s.choices > 0 then
			render.stop_timer(s)
			s.revealing = false
			select_choice(s, #s.choices)
			publish(s, s.available)
		else
			M.dismiss()
		end
		if r.error then
			warn(r.error)
		end
		return
	end
	last_error = nil
	if s.choices and not s.pending then
		if
			vim.tbl_contains(s.choices, function(choice)
				return choice.text == r.text
			end, { predicate = true })
		then
			render.stop_timer(s)
			s.revealing = false
			select_choice(s, #s.choices)
			publish(s, s.available)
			return
		end
		table.insert(s.choices, { text = r.text, metadata = s.metadata })
	end
	if opts.completion.inline then
		render.reveal(s, r.text)
	end
	if not s.pending then
		publish(s, r.text)
	end
end

local function engine_stopped(reason)
	finish_request(current, "Failed")
	M.dismiss()
	warn(reason or "engine stopped")
end

local function request(s)
	local was_waiting = s.spinner ~= nil
	if was_waiting then
		render.hide_spinner(s)
	end
	if not valid(s) then
		return
	end
	local route = runtime.resolve(s.buf, s.path, s.filetype)
	if not route then
		return
	end
	local before, after = context(
		s.buf,
		s.pos,
		route.context_window or opts.context_window,
		route.context_ratio or opts.context_ratio,
		route.context_strategy or opts.context_strategy,
		route.treesitter or opts.treesitter
	)
	local provider = route.provider
	local model = route.model
	-- Exclude paths, URLs and arbitrary strings while allowing org/model tags.
	local label = type(model) == "string"
		and (model:match("^[%w_][%w_.:-]*$") or model:match("^[%w_][%w_.-]*/[%w_][%w_.:-]*$"))
	if provider == "opencode-local" and type(model) == "string" then
		label = label or model:match("^[%w_][%w_.-]*/[%w_][%w_.:-]*#[%w_.-]+$")
	end
	s.metadata = {
		request_id = s.id,
		bufnr = s.buf,
		provider = (provider == "ollama" or provider == "opencode-local" or keys[provider]) and provider or nil,
		model = label,
	}
	s.pending = true
	emit(s, "RequestStarted")
	local key, err = get_key(route)
	if err then
		finish_request(s, "Failed")
		warn(err)
		return
	end
	if not valid(s) then
		finish_request(s, "Cancelled")
		return
	end
	local installer = require("autopilot.install")
	if installer.busy and vim.fn.executable(installer.resolve()) == 0 then
		finish_request(s, "Cancelled")
		return
	end
	if not engine.start(installer.resolve(), receive, engine_stopped, local_enabled) then
		warn("cannot launch engine, run :checkhealth autopilot")
		finish_request(s, "Failed")
		return
	end
	local stream = route.stream
	if stream == nil then
		stream = opts.stream
	end
	local options = route.options
	if s.index and s.index > 1 and provider == "ollama" then
		options = vim.tbl_extend("keep", options or {}, { temperature = 0.6 })
	end
	local may_use_fim = route.mode == "fim" or (provider == "ollama" and route.mode ~= "chat")
	local ok, payload = pcall(vim.json.encode, {
		id = s.id,
		provider = provider,
		options = options,
		model = model,
		stream = stream,
		mode = route.mode or "auto",
		report_mode = true,
		filetype = s.filetype,
		endpoint = provider == "custom" and route.endpoint or nil,
		key = key,
		chat = opts.chat,
		fim_hint = may_use_fim and require("autopilot.fim")(s.buf, opts.fim) or nil,
		prefix = before,
		suffix = after,
	})
	if not ok then
		finish_request(s, "Failed")
		warn("cannot encode context")
		return
	end
	s.route, s.started = route, vim.uv.hrtime()
	if not engine.send(payload) then
		finish_request(s, "Failed")
		M.dismiss()
		warn("cannot contact engine")
	else
		vim.uv.update_time()
		timing.sent(provider, vim.uv.now())
		if opts.spinner and render.can_render() then
			render.animate(s, opts.spinner.generating, "AutopilotSpinner", was_waiting and 0 or 180)
		end
	end
end

local function snapshot()
	serial = serial + 1
	current = {
		id = serial,
		buf = api.nvim_get_current_buf(),
		filetype = vim.bo.filetype,
		path = api.nvim_buf_get_name(0),
		win = api.nvim_get_current_win(),
		pos = api.nvim_win_get_cursor(0),
		tick = api.nvim_buf_get_changedtick(0),
		line = api.nvim_get_current_line(),
	}
	return current
end

local function queue(s, debounce)
	local timer
	vim.uv.update_time()
	local function generate()
		request(s)
		if current == s and not s.pending then
			if s.index and s.index > 1 then
				select_choice(s, #s.choices)
			end
			publish(s, s.available)
		end
	end
	local route = next(opts.provider_throttle_ms) and runtime.resolve(s.buf, s.path, s.filetype)
	local deadline = timing.deadline(route and route.provider)
	local delay = math.max(debounce, deadline - vim.uv.now())
	local waiting = opts.spinner and render.can_render() and delay > debounce
	timer = vim.defer_fn(function()
		if current ~= s or s.timer ~= timer then
			return
		end
		s.timer = nil
		s.queued = false
		if waiting and valid(s) and file_policy(s.path) then
			render.animate(s, opts.spinner.waiting, "AutopilotWaiting", 0, deadline, generate)
		else
			generate()
		end
	end, waiting and debounce or delay)
	s.timer, s.queued = timer, true
end

local function edit_delay()
	local pos = api.nvim_win_get_cursor(0)
	return timing.debounce(
		api.nvim_get_current_buf(),
		api.nvim_buf_get_changedtick(0),
		pos[1],
		pos[2],
		api.nvim_get_current_line(),
		vim.uv.now()
	)
end

local function ensure_request(delay)
	if valid(current) or try_reuse(current) then
		return current
	end
	M.dismiss()
	if not eligible() then
		return
	end
	local s = snapshot()
	if opts.completion.inline and opts.n_completions > 1 then
		s.choices, s.index = {}, 1
	end
	queue(s, delay or (opts.adaptive_debounce.enabled and edit_delay() or opts.debounce_ms))
	return s
end

function M._enabled(name)
	return opts and opts.completion[name] and eligible() or false
end

function M._complete(name, buf, pos, callback)
	if
		not M._enabled(name)
		or buf ~= api.nvim_get_current_buf()
		or not vim.deep_equal(pos, api.nvim_win_get_cursor(0))
	then
		callback()
		return
	end
	local s = ensure_request()
	if s.done then
		callback(s.result)
		return
	end
	s.listeners = s.listeners or {}
	s.listeners[callback] = true
	return function()
		if not s.listeners then
			return
		end
		s.listeners[callback] = nil
		if current == s and not next(s.listeners) and not opts.completion.inline then
			M.dismiss()
		end
	end
end

function M.trigger()
	if not eligible() or not opts.completion.inline or not render.can_render() then
		return
	end
	if valid(current) then
		if current.queued then
			render.stop_timer(current)
			queue(current, 0)
		end
		return
	end
	ensure_request(0)
end

function M.leave()
	timing.reset()
	M.dismiss()
end

local function schedule()
	local delay = opts and opts.adaptive_debounce.enabled and eligible() and edit_delay() or nil
	if current and not valid(current) and not try_reuse(current) then
		M.dismiss()
	end
	if not opts or not opts.completion.inline then
		return
	end
	if render.can_render() and eligible() then
		local s = ensure_request(delay)
		if s.available and not s.mark then
			render.show(s, s.available)
		end
	elseif current then
		if not (opts.completion.blink or opts.completion.cmp or opts.completion.lsp) then
			M.dismiss()
			return
		end
		render.hide(current)
	end
end

function M.visibility(open)
	if not render then
		return
	end
	render.menu_open = open
	schedule()
end

local function cycle(step)
	local s = current
	if not render or not render.can_render() or not valid(s) or not s.choices or #s.choices == 0 then
		return
	end
	local choices, index = s.choices, s.index
	if index > #choices and step > 0 then
		return
	end
	clear(true)
	local next_state = snapshot()
	next_state.choices = choices
	if step > 0 and index == #choices and index < opts.n_completions then
		next_state.index = index + 1
		queue(next_state, 0)
	else
		select_choice(next_state, (index - 1 + step) % #choices + 1)
		publish(next_state, next_state.available)
	end
end

function M.next()
	cycle(1)
end

function M.prev()
	cycle(-1)
end

function M.accept(kind)
	local s = current
	if not render or not render.can_render() or not valid(s) or not s.text then
		return
	end
	local available = s.available or s.text
	local text = available
	if kind == "word" then
		text = text:match("^%s*%S+") or text
	elseif kind == "line" then
		text = text:match("^[^\n]*\n") or text
	end
	local rest = available:sub(#text + 1)
	clear(true)
	local lines = vim.split(text, "\n", { plain = true })
	local row, col = unpack(s.pos)
	local line = api.nvim_get_current_line()
	-- Keep the original match when a partial accept moves the cursor to another line.
	local edit = s.remaining_edit
	if not edit then
		local size, head = overlap(line, col, available)
		local finish = head > 0 and #available:match("^[^\n]*") or #available
		edit = { offset = finish - size, size = size }
	end
	local reuse = math.min(edit.size, math.max(0, #text - edit.offset))
	api.nvim_buf_set_text(s.buf, row - 1, col, row - 1, col + reuse, lines)
	api.nvim_win_set_cursor(0, { row + #lines - 1, (#lines == 1 and col or 0) + #lines[#lines] })
	local next_state = snapshot()
	emit(s, "SuggestionAccepted")
	next_state.metadata = s.metadata
	render.sweep(next_state, row, col, lines)
	if rest ~= "" then
		next_state.remaining_edit = { offset = math.max(0, edit.offset - #text), size = edit.size - reuse }
		next_state.available = rest
		render.show(next_state, rest)
	end
	publish(next_state, rest ~= "" and rest or nil)
end

function M.status(buf)
	if not current or current.buf ~= buf then
		return "Idle"
	end
	if current.pending then
		return "Generating"
	end
	if current.available or current.result then
		return "Ready"
	end
	return current.done and "Idle" or "Waiting"
end

function M.setup(options, state, policy)
	opts, runtime, file_policy = options, state, policy
	timing = require("autopilot.timing").new(opts)
	local_enabled = opts.provider == "opencode-local"
	for _, route in pairs(opts.models_by_filetype) do
		if type(route) == "table" and route.provider == "opencode-local" then
			local_enabled = true
		end
	end
	render = new_render(opts, function(s)
		return current == s
	end, valid, M.dismiss)
end

function M.stop()
	opts, runtime, file_policy = nil, nil, nil
	timing = nil
	M.dismiss()
	render = nil
	engine.stop()
end

M.warn = warn
M.schedule = schedule
return M
