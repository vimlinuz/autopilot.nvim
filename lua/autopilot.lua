local M = {}
local context = require("autopilot.context")
local api = vim.api
local ns = api.nvim_create_namespace("autopilot")
local accept_ns = api.nvim_create_namespace("autopilot.accept")
local runtime
local opts, job, current, timer, last_error
local serial = 0
local next_request_ms = 0
local bindings = {}
local cleanup = {}
local menu_open = false

local function can_render()
	return opts and opts.completion.inline and not menu_open and vim.fn.pumvisible() == 0
end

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

local keys = {
	openai = "OPENAI_API_KEY",
	groq = "GROQ_API_KEY",
	openrouter = "OPENROUTER_API_KEY",
	anthropic = "ANTHROPIC_API_KEY",
	gemini = "GEMINI_API_KEY",
	custom = "AUTOPILOT_API_KEY",
}

local function get_key(route)
	local provider = route.provider
	if provider == "ollama" then
		return
	end
	if route.api_key then
		local ok, key = pcall(route.api_key, provider)
		if not ok or type(key) ~= "string" then
			return nil, "key callback failed"
		end
		return key
	end
	if keys[provider] then
		return vim.env[keys[provider]]
	end
end

local function warn(message)
	if message ~= last_error then
		last_error = message
		vim.notify("autopilot: " .. message, vim.log.levels.WARN)
	end
end

local function stop_timer()
	if timer and not timer:is_closing() then
		timer:stop()
		timer:close()
		timer = nil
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
	stop_timer()
	if current then
		if current.pending and job then
			pcall(vim.fn.chansend, job, vim.json.encode({ cancel = current.id }) .. "\n")
		end
		finish_request(current, "Cancelled")
		if current.text and not replacing then
			emit(current, "SuggestionDismissed")
		end
		if api.nvim_buf_is_valid(current.buf) then
			api.nvim_buf_clear_namespace(current.buf, ns, 0, -1)
			api.nvim_buf_clear_namespace(current.buf, accept_ns, 0, -1)
		end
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

local function show(s, text)
	if s.mark and s.text == text and s.shown_index == s.index then
		return
	end
	if not can_render() then
		return
	end
	s.text, s.shown_index = text, s.index
	local lines = vim.split(text, "\n", { plain = true })
	local preview = { { lines[1], "Comment" } }
	if s.index then
		preview[2] = { ("  %d/%d"):format(s.index, opts.n_completions), "AutopilotIndicator" }
	end
	local extra = {}
	for i = 2, #lines do
		extra[i - 1] = { { lines[i], "Comment" } }
	end
	s.mark = api.nvim_buf_set_extmark(s.buf, ns, s.pos[1] - 1, s.pos[2], {
		id = s.mark,
		virt_text = preview,
		virt_text_pos = "inline",
		virt_lines = extra,
	})
end

-- Fold new chunks into the current reveal without extending its deadline.
local function reveal(s, text)
	local animation = opts.stream_animation
	local visible = s.text or ""
	s.available = text
	if not can_render() or not s.pending or not animation.enabled or not vim.startswith(text, visible) then
		stop_timer()
		s.revealing = false
		show(s, text)
		return
	end
	if s.revealing then
		return
	end

	local interval = math.ceil(1000 / animation.fps)
	local deadline = vim.uv.hrtime() / 1e6 + animation.duration
	local function tick()
		if current ~= s or not s.revealing then
			return
		end
		timer = nil
		if not valid(s) then
			M.dismiss()
			return
		end
		local remaining = deadline - vim.uv.hrtime() / 1e6
		local frames = 1 + math.max(0, math.floor(remaining / interval))
		local prefix = s.text or ""
		local suffix = s.available:sub(#prefix + 1)
		local count = vim.fn.strchars(suffix, 1)
		if frames == 1 or count <= 1 then
			s.revealing = false
			show(s, s.available)
			return
		end
		show(s, prefix .. vim.fn.strcharpart(suffix, 0, math.ceil(count / frames), 1))
		timer = vim.defer_fn(tick, interval)
	end
	s.revealing = true
	tick()
end

local function animate(s, phase, highlight, delay, deadline, finish)
	local frame = 1
	local function tick()
		if current ~= s or s.available or (not deadline and not s.pending) then
			return
		end
		timer = nil
		if not valid(s) then
			M.dismiss()
			return
		end
		local interval = phase.interval
		if deadline then
			vim.uv.update_time()
			interval = math.min(interval, deadline - vim.uv.now())
			if interval <= 0 then
				finish()
				return
			end
		end
		if not can_render() then
			if deadline then
				timer = vim.defer_fn(tick, interval)
			end
			return
		end
		s.spinner = api.nvim_buf_set_extmark(s.buf, ns, s.pos[1] - 1, s.pos[2], {
			id = s.spinner,
			virt_text = { { " " .. phase.frames[frame], highlight } },
			virt_text_pos = "eol",
			priority = 500,
			hl_mode = "combine",
		})
		frame = frame % #phase.frames + 1
		timer = vim.defer_fn(tick, interval)
	end
	if delay > 0 then
		timer = vim.defer_fn(tick, delay)
	else
		tick()
	end
end

local function select_choice(s, index)
	s.index = index
	s.available = s.choices[index].text
	s.metadata = s.choices[index].metadata
	show(s, s.available)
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
		stop_timer()
	end
	if s.spinner then
		api.nvim_buf_del_extmark(s.buf, ns, s.spinner)
		s.spinner = nil
	end
	if r.error or r.text == "" then
		if s.choices and #s.choices > 0 then
			stop_timer()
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
			stop_timer()
			s.revealing = false
			select_choice(s, #s.choices)
			publish(s, s.available)
			return
		end
		table.insert(s.choices, { text = r.text, metadata = s.metadata })
	end
	if opts.completion.inline then
		reveal(s, r.text)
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

local sensitive_patterns = {
	".env",
	".env.*",
	"*.pem",
	"*.key",
	"*.p12",
	"*.pfx",
	"id_rsa",
	"id_ed25519",
	"credentials.json",
	"secrets.json",
	"secrets.yaml",
	"secrets.yml",
	".netrc",
	".npmrc",
	".git-credentials",
	"*.tfvars",
}

local function sensitive(path)
	local name = vim.fs.basename(path)
	for _, pattern in ipairs(opts.sensitive_globs) do
		if pattern:match_str(name) or pattern:match_str(path) then
			return true
		end
	end
	return false
end

local function file_policy(path)
	if path == "" or opts.allow_sensitive_files == true then
		return true
	end
	local target = vim.uv.fs_realpath(path)
	local sensitive_target = target and target ~= path and sensitive(target)
	local policy = opts.allow_sensitive_files
	if policy and policy.ollama_model then
		if not sensitive_target and not sensitive(path) then
			return true
		end
		local overrides = policy.overrides or {}
		local root = vim.fs.root(path, ".git") or vim.fn.getcwd()
		local relative = path:sub(1, #root + 1) == root .. "/" and path:sub(#root + 2)
		local model = overrides[path] or overrides[relative] or overrides[vim.fs.basename(path)] or policy.ollama_model
		return true, { provider = "ollama", model = model, options = policy.options }
	end
	if sensitive_target then
		return false
	end
	local allowed = not sensitive(path)
	if not opts.allow_sensitive_files then
		return allowed
	end
	local root = vim.fs.root(path, ".git") or vim.fn.getcwd()
	local name = vim.fs.basename(path)
	for _, entry in ipairs(opts.allow_sensitive_files or {}) do
		local exact = type(entry) == "string" and entry or entry.path
		if exact == name or exact == path or (exact:find("/", 1, true) and root .. "/" .. exact == path) then
			if type(entry) == "table" then
				return true, { provider = "ollama", model = entry.ollama_model, options = entry.options }
			end
			allowed = true
		end
	end
	return allowed
end

local function request(s)
	local was_waiting = s.spinner ~= nil
	if was_waiting then
		api.nvim_buf_del_extmark(s.buf, ns, s.spinner)
		s.spinner = nil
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
		if opts.spinner and can_render() then
			animate(s, opts.spinner.generating, "AutopilotSpinner", was_waiting and 0 or 180)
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
	local waiting = opts.spinner and can_render() and delay > debounce
	timer = vim.defer_fn(function()
		if current ~= s then
			return
		end
		timer = nil
		if waiting and valid(s) and file_policy(s.path) then
			animate(s, opts.spinner.waiting, "AutopilotWaiting", 0, deadline, generate)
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
	if can_render() and eligible() then
		local s = ensure_request()
		if s.available and not s.mark then
			show(s, s.available)
		end
	elseif current then
		if not (opts.completion.blink or opts.completion.cmp or opts.completion.lsp) then
			M.dismiss()
			return
		end
		api.nvim_buf_clear_namespace(current.buf, ns, 0, -1)
		current.mark, current.spinner = nil, nil
	end
end

local function visibility(open)
	menu_open = open
	schedule()
end

local function cycle(step)
	local s = current
	if not can_render() or not valid(s) or not s.choices or #s.choices == 0 then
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

-- Mask only the inserted bytes, uncovering the editor's own syntax colors.
local function sweep(s, row, col, lines)
	local animation = opts.accept_animation
	if not animation.enabled then
		return
	end
	local spans = {}
	for i, line in ipairs(lines) do
		if line ~= "" then
			table.insert(
				spans,
				{ row = row + i - 2, col = i == 1 and col or 0, text = line, count = vim.fn.strchars(line, 1) }
			)
		end
	end
	if #spans == 0 then
		return
	end
	local started_at = vim.uv.hrtime()
	local interval = math.ceil(1000 / animation.fps)
	local function tick()
		if current ~= s then
			return
		end
		timer = nil
		if not valid(s) then
			M.dismiss()
			return
		end
		local elapsed = (vim.uv.hrtime() - started_at) / 1e6
		if elapsed >= animation.duration then
			api.nvim_buf_clear_namespace(s.buf, accept_ns, 0, -1)
			return
		end
		for _, span in ipairs(spans) do
			local n = math.floor(span.count * elapsed / animation.duration)
			if n ~= span.visible then
				span.visible = n
				local offset = #vim.fn.strcharpart(span.text, 0, n, 1)
				span.id = api.nvim_buf_set_extmark(s.buf, accept_ns, span.row, span.col + offset, {
					id = span.id,
					end_col = span.col + #span.text,
					hl_group = "Comment",
					priority = 200,
				})
			end
		end
		timer = vim.defer_fn(tick, math.min(interval, math.ceil(animation.duration - elapsed)))
	end
	tick()
end

function M.accept(kind)
	local s = current
	if not can_render() or not valid(s) or not s.text then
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
	sweep(next_state, row, col, lines)
	if rest ~= "" then
		show(next_state, rest)
	end
	publish(next_state, rest ~= "" and rest or nil)
end

function M.stop()
	for _, stop in ipairs(cleanup) do
		stop()
	end
	cleanup, menu_open = {}, false
	if runtime then
		runtime.active = false
		runtime = nil
		api.nvim_del_augroup_by_name("AutopilotRuntime")
		api.nvim_del_user_command("Autopilot")
	end
	opts = nil
	next_request_ms = 0
	M.dismiss()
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

local function validate_route(route)
	assert(route.stream == nil or type(route.stream) == "boolean", "stream must be a boolean")
	local size, ratio = route.context_window, route.context_ratio
	assert(
		size == nil or (type(size) == "number" and size > 0 and size % 1 == 0),
		"context_window must be a positive integer"
	)
	assert(
		ratio == nil or (type(ratio) == "number" and ratio >= 0 and ratio <= 1),
		"context_ratio must be between 0 and 1"
	)
	assert(
		route.mode == nil or route.mode == "chat" or route.mode == "fim" or route.mode == "auto",
		"Expected mode 'chat', 'fim' or 'auto'"
	)
	assert(route.mode ~= "fim" or route.provider == "ollama", "FIM requires Ollama")
end

function M.setup(config)
	M.stop()
	opts = vim.tbl_deep_extend("force", {
		provider = "ollama",
		binary = "autopilot-nvim",
		stream = true,
		n_completions = 1,
		completion = { inline = true, blink = false, cmp = false, lsp = false, lsp_inline = false },
		chat = { context_order = "prefix_first", include_examples = false },
		fim = { language_hint = false, indentation_hint = false },
		accept_animation = { enabled = true, duration = 160, fps = 60 },
		stream_animation = { enabled = true, duration = 80, fps = 30 },
		debounce_ms = 350,
		throttle_ms = 1000,
		context_window = 4096,
		context_ratio = 0.75,
		spinner = true,
		models_by_filetype = {},
		model_picker = { model_scope = "buffer" },
		allow_sensitive_files = false,
		extra_sensitive_patterns = {},
		exclude = { "gitcommit", "gitrebase", "dotenv" },
		mappings = {
			accept = "<M-a>",
			word = "<M-w>",
			line = "<M-l>",
			dismiss = "<M-e>",
			next = "<M-]>",
			prev = "<M-[>",
		},
	}, vim.deepcopy(config or {}))
	local interfaces = opts.completion
	assert(type(interfaces) == "table", "completion must be a table")
	for _, name in ipairs({ "inline", "blink", "cmp", "lsp", "lsp_inline" }) do
		assert(type(interfaces[name]) == "boolean", "completion." .. name .. " must be a boolean")
	end
	for name, version in pairs({ lsp = "0.11", lsp_inline = "0.12" }) do
		if interfaces[name] and vim.fn.has("nvim-" .. version) == 0 then
			interfaces[name] = false
			warn(name .. " requires Neovim " .. version .. "+")
		end
	end
	if interfaces.lsp_inline then
		interfaces.inline = false
	end
	assert(
		type(opts.n_completions) == "number" and opts.n_completions >= 1 and opts.n_completions % 1 == 0,
		"n_completions must be a positive integer"
	)
	if opts.n_completions == 1 then
		opts.mappings.next, opts.mappings.prev = nil, nil
	end
	assert(
		type(opts.chat) == "table"
			and (opts.chat.context_order == "prefix_first" or opts.chat.context_order == "suffix_first")
			and type(opts.chat.include_examples) == "boolean",
		"Expected chat.context_order 'prefix_first' or 'suffix_first' and boolean chat.include_examples"
	)
	assert(
		type(opts.fim) == "table"
			and type(opts.fim.language_hint) == "boolean"
			and type(opts.fim.indentation_hint) == "boolean",
		"Expected boolean fim.language_hint and fim.indentation_hint"
	)
	opts.spinner = require("autopilot.spinner")(opts.spinner)
	for _, name in ipairs({ "stream_animation", "accept_animation" }) do
		local animation = opts[name]
		assert(
			type(animation) == "table" and type(animation.enabled) == "boolean",
			"Expected " .. name .. ".enabled boolean"
		)
		for _, key in ipairs({ "duration", "fps" }) do
			local n = animation[key]
			assert(type(n) == "number" and n > 0 and n % 1 == 0, name .. "." .. key .. " must be a positive integer")
		end
	end
	local throttle = opts.throttle_ms
	assert(
		type(throttle) == "number" and throttle >= 0 and throttle % 1 == 0,
		"throttle_ms must be a non-negative integer"
	)
	opts.sensitive_globs = {}
	for _, glob in ipairs(vim.list_extend(vim.deepcopy(sensitive_patterns), opts.extra_sensitive_patterns)) do
		local pattern = (glob:find("/", 1, true) and glob:sub(1, 1) ~= "/") and "**/" .. glob or glob
		table.insert(opts.sensitive_globs, vim.regex([[\c]] .. vim.fn.glob2regpat(pattern)))
	end
	local options = require("autopilot.options")
	opts.options = options(opts.provider, opts.options)
	local function resolve(provider, settings)
		return options(provider, settings, provider == opts.provider and opts.options or nil)
	end
	local policy = opts.allow_sensitive_files
	if type(policy) == "table" and policy.ollama_model ~= nil then
		policy.options = resolve("ollama", policy.options)
		assert(type(policy.ollama_model) == "string" and policy.ollama_model:find("%S"), "Expected an Ollama model")
		assert(policy.overrides == nil or type(policy.overrides) == "table", "Expected a table of model overrides")
		for path, model in pairs(policy.overrides or {}) do
			assert(
				type(path) == "string" and path ~= "" and type(model) == "string" and model:find("%S"),
				"Expected a filename mapped to an Ollama model"
			)
		end
	elseif type(policy) ~= "boolean" then
		assert(vim.islist(policy), "allow_sensitive_files must be a boolean, list or Ollama configuration")
		for _, entry in ipairs(opts.allow_sensitive_files) do
			if type(entry) ~= "string" then
				assert(
					type(entry) == "table"
						and type(entry.path) == "string"
						and type(entry.ollama_model) == "string"
						and entry.ollama_model:find("%S"),
					"Expected a filename or { path, ollama_model }"
				)
				entry.options = resolve("ollama", entry.options)
			end
		end
	end
	validate_route(opts)
	for ft, override in pairs(opts.models_by_filetype) do
		if type(override) ~= "string" then
			local message = "Invalid models_by_filetype entry for " .. tostring(ft)
			assert(
				type(override) == "table" and type(override.model) == "string" and override.model:find("%S"),
				message
			)
			assert(override.provider == "ollama" or keys[override.provider], message .. ": unknown provider")
			validate_route(override)
			override.options = resolve(override.provider, override.options)
			if override.provider == "custom" then
				assert(
					type(override.endpoint) == "string" and override.endpoint:find("%S"),
					message .. ": missing endpoint"
				)
			end
		end
	end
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
