local M = {}
local context = require("autopilot.context")
local api = vim.api
local config = require("autopilot.config")
local get_key, keys = config.get_key, config.keys
local file_policy
local new_render = require("autopilot.render")
local render
local runtime
local opts, job, current, last_error
local serial = 0
local next_request_ms = 0
local bindings = {}
local cleanup = {}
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

-- Only copy public metadata. Deliver after the editor transition so callbacks
-- can safely change plugin state, even when triggered from another autocmd.
local function emit(s, name)
	local data = vim.deepcopy(s.metadata)
	vim.schedule(function()
		api.nvim_exec_autocmds("User", { pattern = "Autopilot" .. name, modeline = false, data = data })
	end)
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
		if current.pending and job then
			pcall(vim.fn.chansend, job, vim.json.encode({ cancel = current.id }) .. "\n")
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

local function valid(s)
	return s
		and current == s
		and eligible()
		and api.nvim_get_current_win() == s.win
		and api.nvim_get_current_buf() == s.buf
		and api.nvim_buf_get_name(s.buf) == s.path
		and vim.bo[s.buf].filetype == s.filetype
		and api.nvim_buf_get_changedtick(s.buf) == s.tick
		and vim.deep_equal(api.nvim_win_get_cursor(0), s.pos)
end

local function select_choice(s, index)
	s.index = index
	s.available = s.choices[index].text
	s.metadata = s.choices[index].metadata
	render.show(s, s.available)
end

local function receive(line)
	local ok, r = pcall(vim.json.decode, line)
	local s = current
	if not ok or type(r) ~= "table" or not s or r.id ~= s.id or not s.pending then
		return
	end
	if not valid(s) then
		M.dismiss()
		return
	end
	if r.error or r.text == "" or r.partial ~= true then
		finish_request(s, r.error and "Failed" or "Finished")
	end
	if not s.pending and not r.error then
		runtime.last = {
			provider = s.route.provider,
			model = s.route.model,
			mode = s.route.mode or "auto",
			actual = r.mode,
			support = r.fim_supported,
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

local function start()
	if job then
		return true
	end
	local partial = ""
	local ok, id = pcall(vim.fn.jobstart, { opts.binary }, {
		clear_env = true,
		env = { PATH = vim.env.PATH, SSL_CERT_FILE = vim.env.SSL_CERT_FILE },
		on_stdout = function(channel, data)
			if channel ~= job then
				return
			end
			for i, chunk in ipairs(data) do
				if i > 1 then
					receive(partial)
					partial = ""
				end
				partial = partial .. chunk
			end
		end,
		on_exit = function(channel)
			if channel == job then
				job = nil
				finish_request(current, "Failed")
				M.dismiss()
				warn("engine stopped")
			end
		end,
	})
	if not ok or id <= 0 then
		warn("cannot launch engine, check binary")
		return false
	end
	job = id
	return true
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
	local before, after =
		context(s.buf, s.pos, route.context_window or opts.context_window, route.context_ratio or opts.context_ratio)
	local provider = route.provider
	local model = route.model
	-- Exclude paths, URLs and arbitrary strings while allowing org/model tags.
	local label = type(model) == "string"
		and (model:match("^[%w_][%w_.:-]*$") or model:match("^[%w_][%w_.-]*/[%w_][%w_.:-]*$"))
	s.metadata = {
		request_id = s.id,
		bufnr = s.buf,
		provider = (provider == "ollama" or keys[provider]) and provider or nil,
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
	if not start() then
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
		fim_hint = provider == "ollama" and route.mode ~= "chat" and require("autopilot.fim")(s.buf, opts.fim) or nil,
		prefix = before,
		suffix = after,
	})
	if not ok then
		finish_request(s, "Failed")
		warn("cannot encode context")
		return
	end
	s.route, s.started = route, vim.uv.hrtime()
	local sent, count = pcall(vim.fn.chansend, job, payload .. "\n")
	if not sent or count == 0 then
		finish_request(s, "Failed")
		M.dismiss()
		warn("cannot contact engine")
	else
		vim.uv.update_time()
		next_request_ms = vim.uv.now() + opts.throttle_ms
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
	}
	return current
end

local function queue(s, debounce)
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
	local deadline = next_request_ms
	local delay = math.max(debounce, deadline - vim.uv.now())
	local waiting = opts.spinner and render.can_render() and delay > debounce
	s.timer = vim.defer_fn(function()
		if current ~= s then
			return
		end
		s.timer = nil
		if waiting and valid(s) and file_policy(s.path) then
			render.animate(s, opts.spinner.waiting, "AutopilotWaiting", 0, deadline, generate)
		else
			generate()
		end
	end, waiting and debounce or delay)
end

local function ensure_request()
	if valid(current) then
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
	queue(s, opts.debounce_ms)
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

local function schedule()
	if current and not valid(current) then
		M.dismiss()
	end
	if not opts or not opts.completion.inline then
		return
	end
	if render.can_render() and eligible() then
		local s = ensure_request()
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

local function visibility(open)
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
	api.nvim_buf_set_text(s.buf, row - 1, col, row - 1, col, lines)
	api.nvim_win_set_cursor(0, { row + #lines - 1, (#lines == 1 and col or 0) + #lines[#lines] })
	local next_state = snapshot()
	emit(s, "SuggestionAccepted")
	next_state.metadata = s.metadata
	render.sweep(next_state, row, col, lines)
	if rest ~= "" then
		render.show(next_state, rest)
	end
	publish(next_state, rest ~= "" and rest or nil)
end

function M.stop()
	for _, stop in ipairs(cleanup) do
		stop()
	end
	cleanup = {}
	if runtime then
		runtime.active = false
		runtime = nil
		api.nvim_del_augroup_by_name("AutopilotRuntime")
		api.nvim_del_user_command("Autopilot")
	end
	opts = nil
	next_request_ms = 0
	M.dismiss()
	render = nil
	if job then
		pcall(vim.fn.chanclose, job, "stdin")
		job = nil
	end
	pcall(api.nvim_del_augroup_by_name, "AutopilotInline")
	for lhs, fn in pairs(bindings) do
		if vim.fn.maparg(lhs, "i", false, true).callback == fn then
			vim.keymap.del("i", lhs)
		end
	end
	bindings = {}
end

function M.setup(settings)
	M.stop()
	local sensitive
	opts, file_policy, sensitive = config.resolve(settings, warn)
	local interfaces = opts.completion
	render = new_render(opts, function(s)
		return current == s
	end, valid, M.dismiss)
	runtime = require("autopilot.runtime")(opts, get_key, file_policy, sensitive, M.dismiss, function(buf)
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
	end)
	local group = api.nvim_create_augroup("AutopilotInline", {})
	local function on(events, fn)
		api.nvim_create_autocmd(events, { group = group, callback = fn })
	end
	local function highlight()
		api.nvim_set_hl(0, "AutopilotWaiting", { default = true, link = "Comment" })
		api.nvim_set_hl(0, "AutopilotIndicator", { default = true, link = "NonText" })
		api.nvim_set_hl(0, "AutopilotSpinner", { default = true, link = "Special" })
	end
	highlight()
	on("ColorScheme", highlight)
	on({ "FileType", "InsertEnter", "TextChangedI", "CursorMovedI", "CompleteDone", "BufFilePost" }, schedule)
	on({ "InsertLeave", "BufLeave", "WinLeave" }, M.dismiss)
	on({ "CompleteChanged", "TextChangedP" }, schedule)
	if interfaces.blink then
		api.nvim_create_autocmd("User", {
			group = group,
			pattern = { "BlinkCmpMenuOpen", "BlinkCmpMenuClose" },
			callback = function(ev)
				visibility(ev.match == "BlinkCmpMenuOpen")
			end,
		})
	end
	if interfaces.cmp then
		table.insert(cleanup, require("autopilot.completion.cmp")(group, visibility))
	end
	if interfaces.lsp or interfaces.lsp_inline then
		table.insert(cleanup, require("autopilot.completion.lsp")(group, interfaces))
	end
	on("VimLeavePre", M.stop)
	if not interfaces.inline then
		return
	end
	for action, lhs in pairs(opts.mappings) do
		if lhs and vim.fn.maparg(lhs, "i") == "" then
			local fn = ({ dismiss = M.dismiss, next = M.next, prev = M.prev })[action]
				or function()
					M.accept(action)
				end
			vim.keymap.set("i", lhs, fn, { desc = "Autopilot " .. action })
			bindings[lhs] = fn
		end
	end
end

return M
