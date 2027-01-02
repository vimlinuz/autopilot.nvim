local overlap = require("autopilot.overlap")
local api = vim.api
local ns = api.nvim_create_namespace("autopilot")
local accept_ns = api.nvim_create_namespace("autopilot.accept")

return function(opts, is_current, valid, dismiss)
	local render = { menu_open = false }
	local function can_render()
		return opts and opts.completion.inline and not render.menu_open and vim.fn.pumvisible() == 0
	end

	local function stop_timer(s)
		local timer = s.timer
		if timer and not timer:is_closing() then
			timer:stop()
			timer:close()
			s.timer = nil
		end
	end

	function render.clear(current)
		if api.nvim_buf_is_valid(current.buf) then
			api.nvim_buf_clear_namespace(current.buf, ns, 0, -1)
			api.nvim_buf_clear_namespace(current.buf, accept_ns, 0, -1)
		end
	end

	function render.hide(current)
		api.nvim_buf_clear_namespace(current.buf, ns, 0, -1)
		current.mark, current.spinner = nil, nil
	end

	function render.hide_spinner(s)
		if s.spinner then
			api.nvim_buf_del_extmark(s.buf, ns, s.spinner)
			s.spinner = nil
		end
	end

	local function show(s, text)
		if s.mark and s.text == text and s.shown_index == s.index then
			return
		end
		if not can_render() then
			return
		end
		s.text, s.shown_index = text, s.index
		local lines = vim.split(text, "\n", { plain = true })
		local _, reuse = overlap(api.nvim_get_current_line(), s.pos[2], text)
		if s.remaining_edit then
			local edit = s.remaining_edit
			reuse = edit.offset + edit.size == #lines[1] and edit.size or 0
		end
		local preview = { { lines[1]:sub(1, #lines[1] - reuse), "Comment" } }
		if s.index then
			preview[2] = { ("  %d/%d"):format(s.index, opts.n_completions), "AutopilotIndicator" }
		end
		local extra = {}
		for i = 2, #lines do
			extra[i - 1] = { { lines[i], "Comment" } }
		end
		s.mark = api.nvim_buf_set_extmark(s.buf, ns, s.pos[1] - 1, s.pos[2], {
			id = s.mark,
			virt_text = preview,
			virt_text_pos = "inline",
			virt_lines = extra,
		})
	end

	-- Fold new chunks into the current reveal without extending its deadline.
	local function reveal(s, text)
		local animation = opts.stream_animation
		local visible = s.text or ""
		s.available = text
		if not can_render() or not s.pending or not animation.enabled or not vim.startswith(text, visible) then
			stop_timer(s)
			s.revealing = false
			show(s, text)
			return
		end
		if s.revealing then
			return
		end

		local interval = math.ceil(1000 / animation.fps)
		local deadline = vim.uv.hrtime() / 1e6 + animation.duration
		local function tick()
			if not is_current(s) or not s.revealing then
				return
			end
			s.timer = nil
			if not valid(s) then
				dismiss()
				return
			end
			local remaining = deadline - vim.uv.hrtime() / 1e6
			local frames = 1 + math.max(0, math.floor(remaining / interval))
			local prefix = s.text or ""
			local suffix = s.available:sub(#prefix + 1)
			local count = vim.fn.strchars(suffix, 1)
			if frames == 1 or count <= 1 then
				s.revealing = false
				show(s, s.available)
				return
			end
			show(s, prefix .. vim.fn.strcharpart(suffix, 0, math.ceil(count / frames), 1))
			s.timer = vim.defer_fn(tick, interval)
		end
		s.revealing = true
		tick()
	end

	local function animate(s, phase, highlight, delay, deadline, finish)
		local frame = 1
		local function tick()
			if not is_current(s) or s.available or (not deadline and not s.pending) then
				return
			end
			s.timer = nil
			if not valid(s) then
				dismiss()
				return
			end
			local interval = phase.interval
			if deadline then
				vim.uv.update_time()
				interval = math.min(interval, deadline - vim.uv.now())
				if interval <= 0 then
					finish()
					return
				end
			end
			if not can_render() then
				if deadline then
					s.timer = vim.defer_fn(tick, interval)
				end
				return
			end
			s.spinner = api.nvim_buf_set_extmark(s.buf, ns, s.pos[1] - 1, s.pos[2], {
				id = s.spinner,
				virt_text = { { " " .. phase.frames[frame], highlight } },
				virt_text_pos = "eol",
				priority = 500,
				hl_mode = "combine",
			})
			frame = frame % #phase.frames + 1
			s.timer = vim.defer_fn(tick, interval)
		end
		if delay > 0 then
			s.timer = vim.defer_fn(tick, delay)
		else
			tick()
		end
	end

	-- Mask only the inserted bytes, uncovering the editor's own syntax colors.
	local function sweep(s, row, col, lines)
		local animation = opts.accept_animation
		if not animation.enabled then
			return
		end
		local spans = {}
		for i, line in ipairs(lines) do
			if line ~= "" then
				table.insert(
					spans,
					{ row = row + i - 2, col = i == 1 and col or 0, text = line, count = vim.fn.strchars(line, 1) }
				)
			end
		end
		if #spans == 0 then
			return
		end
		local started_at = vim.uv.hrtime()
		local interval = math.ceil(1000 / animation.fps)
		local function tick()
			if not is_current(s) then
				return
			end
			s.timer = nil
			if not valid(s) then
				dismiss()
				return
			end
			local elapsed = (vim.uv.hrtime() - started_at) / 1e6
			if elapsed >= animation.duration then
				api.nvim_buf_clear_namespace(s.buf, accept_ns, 0, -1)
				return
			end
			for _, span in ipairs(spans) do
				local n = math.floor(span.count * elapsed / animation.duration)
				if n ~= span.visible then
					span.visible = n
					local offset = #vim.fn.strcharpart(span.text, 0, n, 1)
					span.id = api.nvim_buf_set_extmark(s.buf, accept_ns, span.row, span.col + offset, {
						id = span.id,
						end_col = span.col + #span.text,
						hl_group = "Comment",
						priority = 200,
					})
				end
			end
			s.timer = vim.defer_fn(tick, math.min(interval, math.ceil(animation.duration - elapsed)))
		end
		tick()
	end

	render.can_render = can_render
	render.stop_timer = stop_timer
	render.show = show
	render.reveal = reveal
	render.animate = animate
	render.sweep = sweep
	return render
end
