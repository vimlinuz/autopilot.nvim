local ap = require("autopilot")
local completion = require("autopilot.completion")
local source = {}

function source.is_available()
	return ap._enabled("cmp")
end

function source.get_position_encoding_kind()
	return "utf-8"
end

function source.complete(_, params, callback)
	local ctx = params.context
	ap._complete("cmp", ctx.bufnr, { ctx.cursor.row, ctx.cursor.col - 1 }, function(text)
		callback({ items = completion.items(text), isIncomplete = true })
	end)
end

return function(group, visibility)
	local unregister
	local function register()
		if unregister then
			return
		end
		local ok, cmp = pcall(require, "cmp")
		if not ok then
			return
		end
		local id = cmp.register_source("autopilot", source)
		local open = cmp.event:on("menu_opened", function()
			visibility(true)
		end)
		local close = cmp.event:on("menu_closed", function()
			visibility(false)
		end)
		unregister = function()
			open()
			close()
			cmp.unregister_source(id)
		end
	end
	register()
	if not unregister then
		vim.api.nvim_create_autocmd("InsertEnter", { group = group, callback = register })
	end
	return function()
		if unregister then
			unregister()
		end
	end
end
