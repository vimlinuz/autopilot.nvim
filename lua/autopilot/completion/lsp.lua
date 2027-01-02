local api = vim.api
local ap = require("autopilot")
local completion = require("autopilot.completion")

-- Neovim's in-process RPC transport. No document mirror is needed because the
-- engine reads the active buffer after validating the requested position.
local function server(dispatchers, interfaces)
	local pending, serial, closing = {}, 0, false
	local function terminate()
		if closing then
			return
		end
		closing = true
		for _, cancel in pairs(pending) do
			cancel()
		end
		dispatchers.on_exit(0, 0)
	end

	local function request(method, params, callback, notify)
		serial = serial + 1
		local id = serial
		local function reply(result, err)
			if not pending[id] then
				return
			end
			pending[id] = nil
			if notify then
				notify(id)
			end
			callback(err, result, id)
		end
		local cancel
		pending[id] = function()
			if cancel then
				cancel()
			end
			if closing then
				pending[id] = nil
			else
				reply(nil, { code = -32800, message = "Request cancelled" })
			end
		end
		vim.schedule(function()
			if not pending[id] then
				return
			end
			if method == "initialize" then
				reply({
					capabilities = {
						positionEncoding = "utf-8",
						textDocumentSync = 0,
						completionProvider = interfaces.lsp and {} or nil,
						inlineCompletionProvider = interfaces.lsp_inline or nil,
					},
				})
			elseif method == "shutdown" then
				reply(nil)
			elseif method == "textDocument/completion" or method == "textDocument/inlineCompletion" then
				local inline = method == "textDocument/inlineCompletion"
				local pos = params.position
				local buf = api.nvim_get_current_buf()
				if params.textDocument.uri ~= vim.uri_from_bufnr(buf) then
					reply({})
					return
				end
				cancel = ap._complete(
					inline and "lsp_inline" or "lsp",
					buf,
					{ pos.line + 1, pos.character },
					function(text)
						local items = completion.items(text, inline)
						-- The native menu truncates plain text at the first newline.
						if not inline and text and text:find("\n") then
							local edit = items[1].textEdit
							items[1].insertTextFormat = 2
							edit.newText = edit.newText:gsub([[([\$}])]], [[\%1]])
						end
						reply(inline and items or { items = items, isIncomplete = true })
					end
				)
			else
				reply(nil, { code = -32601, message = "Method not found" })
			end
		end)
		return true, id
	end

	return {
		request = request,
		notify = function(method, params)
			if method == "$/cancelRequest" and pending[params.id] then
				pending[params.id]()
			elseif method == "exit" then
				terminate()
			end
			return true
		end,
		terminate = terminate,
		is_closing = function()
			return closing
		end,
	}
end

return function(group, interfaces)
	local id
	local enabled_inline = {}
	local config = {
		name = "autopilot",
		cmd = function(dispatchers)
			return server(dispatchers, interfaces)
		end,
		on_attach = function(client, buf)
			if interfaces.lsp then
				vim.lsp.completion.enable(true, client.id, buf)
			end
			if interfaces.lsp_inline and not vim.lsp.inline_completion.is_enabled({ bufnr = buf }) then
				enabled_inline[buf] = true
				vim.lsp.inline_completion.enable(true, { bufnr = buf })
			end
		end,
	}
	local function attach(buf)
		if vim.bo[buf].buftype ~= "" then
			return
		end
		local client = id and vim.lsp.get_client_by_id(id)
		if client and not client:is_stopped() then
			if not client.attached_buffers[buf] then
				vim.lsp.buf_attach_client(buf, id)
			end
		else
			id = vim.lsp.start(config, {
				bufnr = buf,
				reuse_client = function()
					return false
				end,
			})
		end
	end
	api.nvim_create_autocmd("BufEnter", {
		group = group,
		callback = function(ev)
			attach(ev.buf)
		end,
	})
	attach(api.nvim_get_current_buf())
	return function()
		local client = id and vim.lsp.get_client_by_id(id)
		if client then
			for buf in pairs(enabled_inline) do
				if api.nvim_buf_is_loaded(buf) then
					vim.lsp.inline_completion.enable(false, { bufnr = buf })
				end
			end
			client:stop(true)
		end
	end
end
