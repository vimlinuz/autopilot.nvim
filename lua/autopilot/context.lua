local api = vim.api

-- Locate a byte offset without copying every line between it and the cursor.
local function position(buf, offset, last)
	local first = 0
	while first < last do
		local mid = math.ceil((first + last) / 2)
		if api.nvim_buf_get_offset(buf, mid) <= offset then
			first = mid
		else
			last = mid - 1
		end
	end
	return first, offset - api.nvim_buf_get_offset(buf, first)
end

return function(buf, pos, window, ratio, strategy, settings)
	local row, col = pos[1] - 1, pos[2]
	local cursor = api.nvim_buf_get_offset(buf, row) + col
	local count = api.nvim_buf_line_count(buf)
	-- Four bytes per code point bounds both reads, even on a huge single line.
	local radius = 4 * window
	local first, start = position(buf, math.max(0, cursor - radius), row)
	local last, finish = count - 1, -1
	if cursor + radius < api.nvim_buf_get_offset(buf, count) then
		last, finish = position(buf, cursor + radius, last)
	end
	local before = table.concat(api.nvim_buf_get_text(buf, first, start, row, col, {}), "\n")
	local after = table.concat(api.nvim_buf_get_text(buf, row, col, last, finish, {}), "\n")
	-- Drop any partial UTF-8 character at the outer edge of the prefix.
	before = before:gsub("^[\128-\191]+", "")
	local left, right = vim.fn.strchars(before), vim.fn.strchars(after)
	local take = math.min(left, math.max(math.floor(window * ratio), window - right))
	before = vim.fn.strcharpart(before, left - take)
	after = vim.fn.strcharpart(after, 0, window - take)
	if strategy and strategy ~= "window" and take > 0 then
		-- A missing parser or incompatible grammar must never block completion.
		local ok, prefix = pcall(require("autopilot.structural"), buf, row, col, before, take, strategy, settings)
		if ok and prefix then
			before = prefix
		end
	end
	return before, after
end
