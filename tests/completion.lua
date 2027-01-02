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
				print("completion tests passed")
				vim.cmd("qa!")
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
