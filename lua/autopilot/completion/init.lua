local overlap = require("autopilot.overlap")
local M = {}

-- All adapters use UTF-8 byte offsets. The engine returns only the missing
-- suffix, while menu filtering and replacement include the typed keyword.
function M.item(text, inline)
	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	local line = vim.api.nvim_get_current_line()
	local reuse = overlap(line, col, text:match("^[^\n]*"))
	local cursor = { line = row - 1, character = col + reuse }
	if inline then
		return { insertText = text, range = { start = { line = row - 1, character = col }, ["end"] = cursor } }
	end
	local before = line:sub(1, col)
	local prefix = vim.fn.matchstr(before, [[\k*$]])
	local full = prefix .. text
	local label = full:match("^[^\n]+") or full:match("[^\n]+") or "Autopilot"
	return {
		label = label,
		detail = "Autopilot",
		kind = 1,
		textEdit = {
			newText = full,
			range = { start = { line = row - 1, character = col - #prefix }, ["end"] = cursor },
		},
	}
end

function M.items(text, inline)
	return text and { M.item(text, inline) } or {}
end

return M
