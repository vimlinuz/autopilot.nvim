local ap = require("autopilot")
local completion = require("autopilot.completion")
local source = {}

function source.new()
	return source
end

function source.enabled()
	return ap._enabled("blink")
end

function source.get_completions(_, ctx, callback)
	return ap._complete("blink", ctx.bufnr, ctx.cursor, function(text)
		callback({
			items = completion.items(text),
			is_incomplete_forward = true,
			is_incomplete_backward = true,
		})
	end)
end

return source
