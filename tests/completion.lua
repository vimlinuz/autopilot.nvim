vim.opt.runtimepath:prepend(vim.fn.getcwd())
rawset(vim.fn, "executable", function()
	return 1
end)
local api = vim.api
local ap = require("autopilot")
local buf = api.nvim_get_current_buf()

local function check_stopped()
	ap.stop()
	ap.dismiss()
	ap.accept()
	ap.next()
	ap.prev()
	assert(not ap._enabled("inline"))
	assert(vim.fn.exists(":Autopilot") == 0)
	assert(vim.fn.exists("#AutopilotInline") == 0)
end

check_stopped()

local function later(ms, fn)
	vim.defer_fn(function()
		local ok, err = xpcall(fn, debug.traceback)
		if not ok then
			print(err)
			vim.cmd("cquit")
		end
	end, ms)
end
later(4000, function()
	error("completion test timed out")
end)

local stdout
local requests = 0
rawset(vim.fn, "jobstart", function(_, options)
	stdout = options.on_stdout
	later(1, function()
		options.on_stdout(9999, { "autopilot 1", "" })
	end)
	return 9999
end)
rawset(vim.fn, "chanclose", function() end)
rawset(vim.fn, "chansend", function(_, data)
	local request = vim.json.decode(data)
	if request.cancel then
		return 1
	end
	requests = requests + 1
	local reply = stdout
	later(10, function()
		reply(9999, { vim.json.encode({ id = request.id, text = "nt", partial = true }), "" })
		local line = vim.json.encode({ id = request.id, text = "ntln!()\nnext" })
		reply(9999, { line:sub(1, 5) })
		reply(9999, { line:sub(6), "" })
		if requests == 1 then
			assert(vim.fn.execute("Autopilot status"):match("First text%s+%d+ ms"))
		end
	end)
	return 1
end)

ap.setup({ model = "test" })
check_stopped()
ap.setup({ model = "test" })
assert(not package.loaded["autopilot.completion"] and not package.loaded["autopilot.completion.lsp"])
assert(not pcall(ap.setup, { completion = { blink = "yes" } }))
assert(not pcall(ap.setup, { completion_reuse = "invalid" }))
local cmp_source
package.loaded.cmp = {
	event = {
		on = function()
			return function() end
		end,
	},
	register_source = function(name, source)
		assert(name == "autopilot" and not cmp_source)
		cmp_source = source
		return 42
	end,
	unregister_source = function(id)
		assert(id == 42)
		cmp_source = nil
	end,
}
local config = {
	model = "test",
	debounce_ms = 20,
	throttle_ms = 0,
	completion = { inline = false, blink = true, cmp = true, lsp = true, lsp_inline = true },
}
api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".lua")
api.nvim_set_current_line("界 pri")
ap.setup(config)
ap.setup(config)
local blink = require("autopilot.completion.blink").new()
local results = {}
local function collect(name)
	return function(result)
		results[name] = result.items
	end
end
local function check_reuse()
	local sent, cancelled, id = 0, 0
	rawset(vim.fn, "chansend", function(_, data)
		local request = vim.json.decode(data)
		if request.cancel then
			cancelled = cancelled + 1
		else
			sent, id = sent + 1, request.id
		end
		return 1
	end)
	local run
	local function wait(ms)
		later(ms, run)
		coroutine.yield()
	end
	local function reply(text, partial)
		stdout(9999, { vim.json.encode({ id = id, text = text, partial = partial }), "" })
	end
	local function type_text(text)
		api.nvim_feedkeys(text, "t", false)
		wait(30)
	end
	local function ghost()
		local ns = api.nvim_get_namespaces().autopilot
		local marks = api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
		return marks[1] and marks[1][4].virt_text[1][1]
	end
	run = coroutine.wrap(function()
		ap.stop()
		api.nvim_buf_set_lines(buf, 0, -1, false, { "local " })
		api.nvim_win_set_cursor(0, { 1, 6 })
		local settings = {
			model = "demo",
			debounce_ms = 5,
			throttle_ms = 0,
			spinner = false,
			stream_animation = { enabled = false },
		}
		ap.setup(vim.tbl_extend("force", settings, { debounce_ms = 5000 }))
		api.nvim_exec_autocmds("CursorMovedI", {})
		wait(30)
		assert(sent == 0)
		ap.trigger()
		ap.trigger()
		wait(40)
		assert(sent == 1)
		reply("done")
		sent = 0
		ap.setup(settings)
		api.nvim_exec_autocmds("CursorMovedI", {})
		wait(40)
		reply("result", true)
		type_text("res")
		assert(ghost() == "ult" and sent == 1)
		reply("result = value")
		type_text("u")
		assert(ghost() == "lt = value" and sent == 1)
		type_text("x")
		assert(not ghost() and sent == 2)
		reply("a", true)
		type_text("a")
		assert(not ghost() and sent == 2)
		type_text("b")
		assert(sent == 3 and cancelled == 1)

		settings.completion_reuse = "optimistic"
		ap.setup(settings)
		api.nvim_exec_autocmds("CursorMovedI", {})
		wait(40)
		local count = sent
		reply("c", true)
		type_text("c")
		type_text("d")
		assert(not ghost() and sent == count)
		reply("cde", true)
		assert(ghost() == "e")
		wait(170)
		assert(sent == count)
		type_text("e")
		type_text("f")
		reply("cdex", true)
		wait(30)
		assert(not ghost() and sent == count + 1)
		reply("g", true)
		type_text("g")
		type_text("h")
		wait(180)
		assert(sent == count + 2)
		print("completion tests passed")
		vim.cmd("qa!")
	end)
	run()
end

local function check_overlap()
	ap.stop()
	local overlap = require("autopilot.overlap")
	assert(overlap("outer()", 6, "inner()") == 0)
	assert(overlap("inner())", 7, "x)") == 0)
	assert(overlap("outer()", 6, "inner())") == 1)
	assert(overlap("foo() + bar", 4, "x)") == 0)
	assert(overlap("items[]", 6, "i]") == 1)
	assert(overlap("{}", 1, "key = 1}") == 1)
	assert(overlap("foo()", 4, "x") == 0)
	assert(overlap("foo();", 4, "x);") == 2)
	assert(overlap("value.name + other", 5, "Item.name") == 5)
	assert(overlap("foo()", 4, "\n  inner()\n)") == 1)
	assert(overlap("foo()", 4, "\n  inner()") == 0)
	assert(overlap("界末尾", #"界", "新末尾") == #"末尾")
	assert(overlap("foo()", 4, "x)\nbody") == 1)
	local prefix = "local function bye("
	local body = 'name)\n  return "Bye, " .. name .. "!"\nend'
	api.nvim_buf_set_lines(buf, 0, -1, false, { prefix .. ")" })
	api.nvim_win_set_cursor(0, { 1, #prefix })
	local completion = require("autopilot.completion")
	for _, inline in ipairs({ false, true }) do
		local item = completion.item(body, inline)
		local range = inline and item.range or item.textEdit.range
		assert(range.start.character == #prefix and range["end"].character == #prefix + 1)
	end
	rawset(vim.fn, "chansend", function(_, data)
		local request = vim.json.decode(data)
		if request.id then
			later(5, function()
				stdout(9999, { vim.json.encode({ id = request.id, text = body }), "" })
			end)
		end
		return 1
	end)
	ap.setup({
		provider = "opencode-local",
		model = "opencode/big-pickle",
		debounce_ms = 0,
		throttle_ms = 0,
		accept_animation = { enabled = false },
	})
	api.nvim_exec_autocmds("CursorMovedI", {})
	later(60, function()
		local ns = api.nvim_get_namespaces().autopilot
		local marks = api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })
		assert(marks[1][4].virt_text[1][1] == "name")
		ap.accept()
		assert(vim.deep_equal(api.nvim_buf_get_lines(buf, 0, -1, false), {
			prefix .. "name)",
			'  return "Bye, " .. name .. "!"',
			"end",
		}))
		api.nvim_buf_set_lines(buf, 0, -1, false, { prefix .. ")" })
		api.nvim_win_set_cursor(0, { 1, #prefix })
		api.nvim_exec_autocmds("CursorMovedI", {})
		later(60, function()
			ap.accept("line")
			assert(api.nvim_buf_get_lines(buf, 0, 1, false)[1] == prefix .. "name)")
			ap.accept()
			assert(api.nvim_buf_get_lines(buf, 2, 3, false)[1] == "end")
			local cases = {
				{ "outer(", ")", "inner()", "outer(inner())" },
				{ "outer(", ")", "inner())", "outer(inner())" },
				{ "foo(", ")", "\n  inner()\n)", "foo(\n  inner()\n)", "line" },
				{ "foo(", ");", "x);", "foo(x);" },
				{ "value", ".name + other", "Item.name", "valueItem.name + other" },
				{ "foo(", ") + bar", "x", "foo(x) + bar" },
				{ "foo(", ")", "a + b)", "foo(a + b)", "word" },
				{ "界", "末尾", "新末尾", "界新末尾" },
			}
			local function run(i)
				local c = cases[i]
				if not c then
					check_reuse()
					return
				end
				body = c[3]
				api.nvim_buf_set_lines(buf, 0, -1, false, { c[1] .. c[2] })
				api.nvim_win_set_cursor(0, { 1, #c[1] })
				api.nvim_exec_autocmds("CursorMovedI", {})
				later(90, function()
					if c[5] then
						ap.accept(c[5])
					end
					ap.accept()
					local actual = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
					assert(actual == c[4], i .. " got " .. actual)
					run(i + 1)
				end)
			end
			run(1)
		end)
	end)
end
local function native_menu()
	ap.stop()
	assert(not vim.lsp.inline_completion.is_enabled({ bufnr = buf }))
	api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".lua")
	vim.cmd("set completeopt=menu,menuone,noselect")
	config.completion = { inline = false, lsp = true }
	ap.setup(config)
	later(80, function()
		vim.lsp.completion.get()
		later(150, function()
			assert(vim.fn.pumvisible() == 1)
			api.nvim_feedkeys(vim.keycode("<C-n><C-y>"), "t", false)
			later(50, function()
				assert(vim.deep_equal(api.nvim_buf_get_lines(buf, 0, -1, false), { "界 println!()", "next" }))
				assert(requests == 3)
				check_overlap()
			end)
		end)
	end)
end
local function check()
	assert(requests == 1, requests)
	for _, name in ipairs({ "blink", "cmp", "lsp" }) do
		local item = assert(results[name] and results[name][1], name)
		assert(item.label == "println!()" and item.textEdit.newText == "println!()\nnext")
		assert(item.textEdit.range.start.character == 4 and item.textEdit.range["end"].character == 7)
	end
	local inline = results.inline[1]
	assert(inline.insertText == "ntln!()\nnext" and inline.range.start.character == 7)
	assert(not results.cancelled and not results.cancelled_lsp)
	assert(#api.nvim_buf_get_extmarks(buf, api.nvim_get_namespaces().autopilot, 0, -1, {}) == 0)
	local ctx = { bufnr = buf, cursor = api.nvim_win_get_cursor(0) }
	blink:get_completions(ctx, collect("cached"))
	assert(results.cached[1].label == "println!()")
	ap.stop()
	assert(not cmp_source and not blink:enabled())
	assert(not vim.lsp.inline_completion.is_enabled({ bufnr = buf }))
	config.completion = { inline = true, blink = true }
	ap.setup(config)
	api.nvim_exec_autocmds("CursorMovedI", {})
	api.nvim_exec_autocmds("User", { pattern = "BlinkCmpMenuOpen" })
	blink:get_completions(ctx, collect("menu"))
	later(80, function()
		assert(requests == 2 and results.menu[1])
		local ns = api.nvim_get_namespaces().autopilot
		assert(#api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) == 0)
		api.nvim_exec_autocmds("User", { pattern = "BlinkCmpMenuClose" })
		assert(#api.nvim_buf_get_extmarks(buf, ns, 0, -1, {}) == 1)
		api.nvim_buf_set_name(buf, vim.fn.tempname() .. ".pem")
		blink:get_completions(ctx, collect("blocked"))
		later(80, function()
			assert(requests == 2 and #results.blocked == 0)
			assert(#vim.lsp.get_clients({ name = "autopilot" }) == 0)
			native_menu()
		end)
	end)
end

later(100, function()
	local clients = vim.lsp.get_clients({ name = "autopilot", bufnr = buf })
	assert(#clients == 1)
	local client = clients[1]
	assert(client.offset_encoding == "utf-8")
	assert(vim.lsp.inline_completion.is_enabled({ client_id = client.id, bufnr = buf }))
	api.nvim_feedkeys("A", "t", false)
	later(30, function()
		local ctx = { bufnr = buf, cursor = api.nvim_win_get_cursor(0) }
		assert(blink:enabled() and cmp_source:is_available())
		blink:get_completions(ctx, collect("blink"))
		local cancel = blink:get_completions(ctx, collect("cancelled"))
		cancel()
		cmp_source:complete({ context = { bufnr = buf, cursor = { row = 1, col = 8 } } }, collect("cmp"))
		local params = vim.lsp.util.make_position_params(0, client.offset_encoding)
		local ok, id = client:request("textDocument/completion", params, function(_, result)
			results.cancelled_lsp = result
		end, buf)
		assert(ok)
		client:cancel_request(id)
		client:request("textDocument/completion", params, function(err, result)
			assert(not err)
			results.lsp = result.items
		end, buf)
		client:request("textDocument/inlineCompletion", params, function(err, result)
			assert(not err)
			results.inline = result
		end, buf)
		later(100, check)
	end)
end)
