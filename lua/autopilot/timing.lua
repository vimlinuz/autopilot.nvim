local M = {}

function M.new(opts)
	local deadlines = {}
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

	local function bucket(provider)
		if opts.provider_throttle_ms[provider] then
			return provider, opts.provider_throttle_ms[provider]
		end
		return false, opts.throttle_ms
	end

	function timing.deadline(provider)
		local key = bucket(provider)
		return deadlines[key] or 0
	end

	function timing.sent(provider, now)
		local key, interval = bucket(provider)
		deadlines[key] = now + interval
	end

	return timing
end

return M
