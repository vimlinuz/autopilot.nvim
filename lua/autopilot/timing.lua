local M = {}

function M.new(opts)
	local deadline = 0
	local previous, last_edit
	local timing = {}

	function timing.reset()
		previous, last_edit = nil, nil
	end

	function timing.debounce(buf, tick, row, col, line, now)
		local adaptive = opts.adaptive_debounce
		local delay = opts.debounce_ms
		if not adaptive.enabled then
			return delay
		end
		local old = previous
		if not old or old.buf ~= buf then
			last_edit = nil
		elseif old.tick ~= tick then
			if row == old.row + 1 and line:sub(1, col):match("^%s*$") then
				delay = adaptive.newline_ms
			elseif row == old.row and col > old.col and line:sub(col, col):find("[=(]") then
				delay = adaptive.trigger_ms
			elseif not last_edit or now - last_edit >= adaptive.slow_threshold_ms then
				delay = adaptive.slow_ms
			end
			last_edit = now
		elseif row == old.row and col == old.col then
			return old.delay
		end
		previous = { buf = buf, tick = tick, row = row, col = col, delay = delay }
		return delay
	end

	function timing.deadline()
		return deadline
	end

	function timing.sent(now)
		deadline = now + opts.throttle_ms
	end

	return timing
end

return M
