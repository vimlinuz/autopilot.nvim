-- luacheck: globals vim.bo
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local ap = require("autopilot")
local api = vim.api
local context = require("autopilot.context")
local function check_context(lines, pos, size, ratio, left, right)
	api.nvim_buf_set_lines(0, 0, -1, false, lines)
	local before, after = context(0, pos, size, ratio)
	assert(before == left and after == right, vim.inspect({ before, after }))
end
check_context({ "abcdefghijk" }, { 1, 6 }, 4, 0.75, "def", "g")
check_context({ "abcdefghijk" }, { 1, 1 }, 4, 0.75, "a", "bcd")
check_context({ "abc", "def", "gh" }, { 2, 2 }, 6, 0.5, "\nde", "f\ng")
check_context({ "你好😃世界" }, { 1, 10 }, 3, 0.67, "好😃", "世")
do
	local config = require("autopilot.config")
	local opts = config.resolve({
		context_strategy = "hybrid",
		treesitter = { signatures = false },
		models_by_filetype = {
			lua = {
				provider = "ollama",
				model = "demo",
				context_strategy = "treesitter",
				treesitter = { declarations = false },
			},
		},
	})
	local route = opts.models_by_filetype.lua
	assert(not route.treesitter.signatures and not route.treesitter.declarations and route.treesitter.imports)
	local buf = api.nvim_create_buf(false, true)
	local function select_context(ft, lines, strategy, settings)
		vim.bo[buf].filetype = ft
		api.nvim_buf_set_lines(buf, 0, -1, false, lines)
		local pos = { #lines - 1, 9 }
		local before, after = context(buf, pos, 100, 0.75, strategy, settings)
		assert(after == lines[#lines - 1]:sub(10) .. "\n" .. lines[#lines])
		assert(vim.fn.strchars(before .. after) <= 100)
		assert(vim.endswith(before, "return x "))
		return before
	end
	local lines = {
		'local x = require("界")',
		"-- " .. string.rep("z", 150),
		"local function test()",
		"return x + 1",
		"end",
	}
	local window = select_context("unknown_language", lines, "window")
	assert(select_context("unknown_language", lines, "hybrid", opts.treesitter) == window)
	for _, strategy in ipairs({ "hybrid", "treesitter" }) do
		local prefix = select_context("lua", lines, strategy, route.treesitter)
		assert(vim.startswith(prefix, lines[1] .. "\n"), prefix)
		assert(vim.endswith(prefix, lines[3] .. "\nreturn x "), prefix)
		assert((prefix:find("zzz") ~= nil) == (strategy == "hybrid"))
	end
	route.treesitter.imports = false
	assert(select_context("lua", lines, "treesitter", route.treesitter) == window)
	api.nvim_buf_delete(buf, { force = true })
	buf = api.nvim_create_buf(false, true)
	local c = {
		"#include <stdio.h>",
		"int helper(int a) {",
		"return a;",
		"}",
		"int x = 2;",
		"int test(void) {",
		"// " .. string.rep("z", 150),
		"return x + 1;",
		"}",
	}
	local prefix = select_context("c", c, "treesitter", {
		imports = true,
		declarations = true,
		signatures = true,
		enclosing_scope = true,
	})
	assert(prefix == table.concat({ c[1], c[2], c[5], c[6], "return x " }, "\n"), prefix)
	api.nvim_buf_delete(buf, { force = true })
end
local long = string.rep("界", 20000)
check_context({ long .. long }, { 1, #long }, 4, 0.5, "界界", "界界")
check_context({ "abc" }, { 1, 3 }, 2, 0, "bc", "")
check_context({ "" }, { 1, 0 }, 4, 1, "", "")
for _, invalid in ipairs({ 0, -1, 1.5, "3" }) do
	assert(not pcall(ap.setup, { n_completions = invalid }))
end
assert(not pcall(ap.setup, { stream = "yes" }))
assert(not pcall(ap.setup, { chat = { context_order = "invalid" } }))
assert(not pcall(ap.setup, { chat = { include_examples = "yes" } }))
assert(not pcall(ap.setup, { fim = { language_hint = "yes" } }))
do
	local hint = require("autopilot.fim")
	local buf = api.nvim_create_buf(false, true)
	local bo = vim.bo[buf]
	local both = { language_hint = true, indentation_hint = true }
	bo.filetype = "rust"
	bo.expandtab = true
	bo.shiftwidth = 4
	assert(hint(buf, {}) == nil)
	assert(hint(buf, both) == "// Language: Rust\n// Indentation: 4 spaces\n\n")
	bo.filetype = "python"
	assert(hint(buf, { language_hint = true }) == "# Language: Python\n\n")
	bo.filetype = "lua"
	bo.expandtab = true
	bo.shiftwidth = 0
	bo.tabstop = 2
	assert(hint(buf, both) == "-- Language: Lua\n-- Indentation: 2 spaces\n\n")
	bo.expandtab = false
	assert(hint(buf, { indentation_hint = true }) == "-- Indentation: tabs\n\n")
	bo.filetype = "unknown"
	bo.commentstring = ""
	assert(hint(buf, both) == nil)
	bo.commentstring = "; %s"
	assert(hint(buf, { language_hint = true }) == "; Language: Unknown\n\n")
	api.nvim_buf_delete(buf, { force = true })
end
assert(not pcall(ap.setup, { accept_animation = { fps = 0 } }))
assert(not pcall(ap.setup, { stream_animation = { fps = 0 } }))
assert(not pcall(ap.setup, { stream_animation = { duration = -1 } }))
assert(not pcall(ap.setup, { stream_animation = { enabled = 1 } }))
assert(not pcall(ap.setup, { context_strategy = "invalid" }))
assert(not pcall(ap.setup, { treesitter = { imports = 1 } }))
assert(not pcall(ap.setup, { context_window = 0 }))
assert(
	not pcall(ap.setup, { models_by_filetype = { lua = { provider = "ollama", model = "demo", context_ratio = 1.1 } } })
)
for _, invalid in ipairs({
	{ endpoint = "bad" },
	{ num_predict = -1 },
	{ top_p = 2 },
	{ stop = { "" } },
	{ top_k = 1.5 },
}) do
	assert(not pcall(ap.setup, { options = invalid }))
end
assert(not pcall(ap.setup, { provider = "openai", options = { num_predict = 32 } }))
local config = {
	options = { temperature = 0.2, max_tokens = 80 },
	chat = { context_order = "suffix_first" },
	binary = vim.fn.getcwd() .. "/result/bin/autopilot-nvim",
	provider = "custom",
	endpoint = vim.env.MOCK,
	api_key = function()
		return "synthetic"
	end,
	model = "demo",
	extra_sensitive_patterns = { "private/**" },
	allow_sensitive_files = {
		".env.example",
		{ path = "config/credentials.json", ollama_model = "private-model" },
	},
	models_by_filetype = {
		markdown = "writer",
		python = { provider = "openai", model = "cloud", stream = false },
		rust = { provider = "ollama", model = "local", context_window = 3 },
		nix = {
			provider = "custom",
			model = "other",
			options = { temperature = 0 },
			endpoint = vim.env.MOCK .. "/other",
			api_key = function(provider)
				return provider .. "-key"
			end,
		},
	},
	debounce_ms = 30,
	mappings = { accept = "<F6>", word = "<F7>", line = "<F8>" },
}
assert(not pcall(ap.setup, { provider = "openai", mode = "fim" }))
ap.setup(config)
ap.setup(config)
local function marks()
	return api.nvim_buf_get_extmarks(0, api.nvim_get_namespaces().autopilot, 0, -1, { details = true })
end
local function keys(k)
	api.nvim_feedkeys(api.nvim_replace_termcodes(k, true, false, true), "t", false)
end
local function later(ms, fn)
	vim.defer_fn(function()
		local ok, err = pcall(fn)
		if not ok then
			print(err)
			vim.cmd("cquit")
		end
	end, ms)
end
-- Inspect synthetic requests before they reach the engine. Never contact a cloud provider.
local functions = vim.fn
local send = functions.chansend
local requests = {}
vim.fn.setenv("OPENAI_API_KEY", "openai-key")
rawset(functions, "chansend", function(_, data)
	local payload = vim.json.decode(data)
	if not payload.cancel then
		table.insert(requests, payload)
	end
end)
local events = {}
api.nvim_create_autocmd("User", {
	pattern = "Autopilot*",
	callback = function(event)
		table.insert(events, { event.match, event.data })
	end,
})
local function check_events(expected, model)
	local names = {}
	for _, event in ipairs(events) do
		local data = event[2]
		assert(type(data.request_id) == "number")
		assert(
			vim.deep_equal(data, {
				request_id = data.request_id,
				bufnr = api.nvim_get_current_buf(),
				provider = "custom",
				model = model or "demo",
			}),
			vim.inspect(data)
		)
		table.insert(names, event[1]:sub(#"Autopilot" + 1))
	end
	assert(table.concat(names, " ") == expected, vim.inspect(events))
end

local function test_choices()
	events = {}
	assert(vim.fn.maparg("<M-]>", "i") == "")
	config.n_completions = 2
	config.mappings.next, config.mappings.prev = "<F9>", "<F10>"
	ap.setup(config)
	keys("<C-u>cycle")
	local function check(expected, position)
		local m = marks()
		assert(#m == 1 and m[1][4].virt_text[1][1] == expected, vim.inspect(m))
		assert(vim.deep_equal(m[1][4].virt_text[2], { position, "AutopilotIndicator" }), vim.inspect(m))
	end
	later(350, function()
		check("one", "  1/2")
		keys("<F9><F9>")
	end)
	later(700, function()
		check("two", "  2/2")
		keys("<F10>")
	end)
	later(800, function()
		check("one", "  1/2")
		keys("<F9>")
	end)
	later(900, function()
		check("two", "  2/2")
		keys("<F9>")
	end)
	later(1000, function()
		check("one", "  1/2")
		keys("<F10><F6>")
	end)
	later(1100, function()
		assert(api.nvim_get_current_line() == "cycletwo", api.nvim_get_current_line())
		assert(#marks() == 0)
		ap.stop()
		assert(vim.fn.maparg("<F9>", "i") == "")
		check_events("RequestStarted RequestFinished RequestStarted RequestFinished SuggestionAccepted")
		assert(events[1][2].request_id == events[2][2].request_id)
		assert(events[3][2].request_id == events[5][2].request_id)
		events = {}
		ap.setup(config)
		keys("<C-u>cycle")
	end)
	later(1450, function()
		check("two", "  1/2")
		ap.dismiss()
		ap.dismiss()
	end)
	later(1550, function()
		check_events("RequestStarted RequestFinished SuggestionDismissed")
		events = {}
		config.api_key = function()
			error("secret")
		end
		config.model = "/private/model"
		ap.setup(config)
		keys("<C-u>failure")
		later(200, function()
			assert(
				#events == 2 and events[1][1] == "AutopilotRequestStarted" and events[2][1] == "AutopilotRequestFailed",
				vim.inspect(events)
			)
			assert(events[2][2].model == nil and vim.deep_equal(events[1][2], events[2][2]))
			vim.cmd("qa!")
		end)
	end)
end

local function test_editor()
	rawset(functions, "chansend", send)
	assert(#requests == 3, vim.inspect(requests))
	local cloud, local_model, custom = unpack(requests)
	assert(not cloud.options and not local_model.options)
	assert(custom.options.temperature == 0 and custom.options.max_tokens == 80)
	assert(cloud.chat.context_order == "suffix_first" and local_model.chat.include_examples == false)
	assert(cloud.stream == false and local_model.stream and custom.stream)
	assert(#cloud.prefix > 3 and local_model.prefix == cloud.prefix:sub(-3))
	assert(local_model.mode == "auto" and cloud.mode == "auto" and custom.mode == "auto")
	assert(cloud.provider == "openai" and cloud.model == "cloud" and cloud.key == "openai-key" and not cloud.endpoint)
	assert(
		local_model.provider == "ollama"
			and local_model.model == "local"
			and not local_model.key
			and not local_model.endpoint
	)
	assert(custom.provider == "custom" and custom.key == "custom-key" and custom.endpoint == vim.env.MOCK .. "/other")
	assert(#marks() == 0)
	api.nvim_set_option_value("cursorline", true, { win = 0 })
	config.models_by_filetype.rust = nil
	config.stream_animation = { duration = 500, fps = 10 }
	ap.setup(config)
	api.nvim_set_option_value("filetype", "markdown", { buf = 0 })
	events = {}
	keys("<C-u>slow")
	later(280, function()
		local spinner = marks()
		assert(#spinner == 1 and spinner[1][4].virt_text_pos == "eol", vim.inspect(spinner))
		assert(spinner[1][4].hl_mode == "combine")
		local dots = spinner[1][4].virt_text[1]
		assert(vim.fn.strdisplaywidth(dots[1]) == 4 and dots[2] == "AutopilotSpinner")
		assert(api.nvim_get_current_line() == "slow")
		api.nvim_set_option_value("filetype", "rust", { buf = 0 })
		vim.cmd("Autopilot model runtime-rust")
		keys("<C-u>pub fn ")
		later(150, function()
			local m = marks()
			assert(
				#m == 1 and ("firs"):find(m[1][4].virt_text[1][1], 1, true) == 1 and #m[1][4].virt_text[1][1] < 4,
				vim.inspect(m)
			)
		end)
		later(800, function()
			local m = marks()
			assert(#m == 1 and m[1][4].virt_lines[1][1][1] == "third", vim.inspect(m))
			assert(#m[1][4].virt_text == 1)
			assert(#m[1][4].virt_lines[1] == 1, vim.inspect(m))
			local function sweep_marks()
				return api.nvim_buf_get_extmarks(
					0,
					api.nvim_get_namespaces()["autopilot.accept"],
					0,
					-1,
					{ details = true }
				)
			end
			keys("<F7>")
			later(50, function()
				assert(api.nvim_get_current_line() == "pub fn first", api.nvim_get_current_line())
				assert(#marks()[1][4].virt_lines[1] == 1)
				assert(sweep_marks()[1][4].end_col == #"pub fn first")
				keys("<F8>")
				later(50, function()
					assert(api.nvim_buf_get_lines(0, 0, 1, false)[1] == "pub fn first second")
					assert(#sweep_marks() == 1 and sweep_marks()[1][4].end_col == #"pub fn first second")
					keys("<F6>")
					later(50, function()
						assert(api.nvim_get_current_line() == "third")
						assert(#marks() == 0)
						assert(#sweep_marks() == 1 and sweep_marks()[1][2] == 1)
						later(180, function()
							assert(#sweep_marks() == 0)
							ap.stop()
							assert(vim.fn.maparg("<F6>", "i") == "")
							assert(
								events[2][1] == "AutopilotRequestCancelled" and events[2][2].model == "writer",
								vim.inspect(events)
							)
							table.remove(events, 1)
							table.remove(events, 1)
							check_events(
								"RequestStarted RequestCancelled SuggestionAccepted SuggestionAccepted SuggestionAccepted",
								"runtime-rust"
							)
							test_choices()
						end)
					end)
				end)
			end)
		end)
	end)
end

local function switch_filetype(i)
	local ft = ({ "python", "rust", "nix", "gitcommit" })[i]
	if not ft then
		test_editor()
		return
	end
	api.nvim_set_option_value("filetype", ft, { buf = 0 })
	later(120, function()
		switch_filetype(i + 1)
	end)
end
local cases = {
	{ "default.pem", nil, nil, "default" },
	{ "optin.pem", "cloud", nil, "all" },
	{ ".env", nil, "dotenv", "local" },
	{ ".env", "env-model", "dotenv", "include-dotenv" },
	{ "other/credentials.json", "credentials-model" },
	{ "config/credentials.json", "config-model" },
	{ "private/subdir/data.lua", "sensitive-model" },
	{ "server.key", "sensitive-model" },
	{ "public.py", "cloud" },
	{ ".env", nil, nil, "list" },
	{ ".env.production" },
	{ "private/subdir/data.lua" },
	{ "server.KEY" },
	{ "other/credentials.json" },
	{ "config/credentials.json", "private-model" },
	{ ".env.example", "cloud" },
	{ ".env.example", nil, "dotenv" },
	{ "blocked.pem" },
}
local function check_file(i)
	local case = cases[i]
	if not case then
		ap.setup(config)
		api.nvim_buf_set_name(0, "example.lua")
		switch_filetype(1)
		return
	end
	if case[4] then
		local settings = vim.deepcopy(config)
		settings.stream = false
		if case[4] == "default" then
			settings.allow_sensitive_files = nil
		elseif case[4] == "all" then
			settings.allow_sensitive_files = true
		elseif case[4] == "local" or case[4] == "include-dotenv" then
			if case[4] == "include-dotenv" then
				settings.exclude = { "gitcommit", "gitrebase" }
			end
			settings.allow_sensitive_files = {
				ollama_model = "sensitive-model",
				options = { num_predict = 32 },
				overrides = {
					[".env"] = "env-model",
					["credentials.json"] = "credentials-model",
					["config/credentials.json"] = "config-model",
				},
			}
		end
		ap.setup(settings)
	end
	api.nvim_buf_set_name(0, case[1])
	api.nvim_set_option_value("filetype", case[3] or "python", { buf = 0 })
	keys(i == 1 and "ix" or "x")
	later(120, function()
		if case[2] then
			local payload = table.remove(requests)
			assert(payload and payload.model == case[2] and payload.stream == false, case[1])
			if case[2] ~= "cloud" then
				if case[4] == "local" or case[4] == "include-dotenv" then
					assert(vim.deep_equal(payload.options, { num_predict = 32 }))
				end
				assert(payload.provider == "ollama" and not payload.key and not payload.endpoint)
			end
		end
		assert(#requests == 0, case[1] .. vim.inspect(requests))
		check_file(i + 1)
	end)
end
assert(not pcall(ap.setup, { throttle_ms = -1 }))
assert(not pcall(ap.setup, { throttle_ms = 1.5 }))
for _, name in ipairs({ "dots", "braille", "pulse", "orbit" }) do
	ap.setup({ spinner = name, binary = config.binary })
end
assert(not pcall(ap.setup, { spinner = "unknown" }))
local custom =
	{ waiting = { frames = { "a", "b" }, interval = 300 }, generating = { frames = { "x", "y" }, interval = 100 } }
for _, bad in ipairs({
	{ frames = {}, interval = 100 },
	{ frames = { "a" }, interval = 0 },
	{ frames = { "a\nb" }, interval = 100 },
}) do
	assert(not pcall(ap.setup, { spinner = { waiting = bad, generating = custom.generating } }))
end
ap.setup(vim.tbl_extend("force", config, { spinner = custom }))
local function check_animation(pattern, hl)
	local m = marks()
	assert(#m == 1, vim.inspect(m))
	local chunk = m[1][4].virt_text[1]
	assert(chunk[1]:match(pattern) and chunk[2] == hl, vim.inspect(chunk))
end
keys("ia")
later(100, function()
	assert(#requests == 1)
	keys("b")
end)
later(200, function()
	assert(#requests == 1)
	keys("c")
end)
later(850, function()
	check_animation("^ [ab]$", "AutopilotWaiting")
	assert(#requests == 1)
end)
later(1200, function()
	check_animation("^ [xy]$", "AutopilotSpinner")
	assert(#requests == 2 and requests[2].prefix:sub(-3) == "abc", vim.inspect(requests))
	keys("d")
end)
later(1300, function()
	check_animation("^ [ab]$", "AutopilotWaiting")
	ap.dismiss()
end)
later(2250, function()
	assert(#marks() == 0)
	assert(#requests == 2)
	requests = {}
	config.throttle_ms = 0
	keys("<Esc>")
	later(50, function()
		ap.setup(config)
		api.nvim_buf_set_lines(0, 0, -1, false, { "" })
		check_file(1)
	end)
end)
