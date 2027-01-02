local api = vim.api

return function(opts, runtime, sensitive, request_state)
	local function buffer_status(buf, ft, route)
		return not runtime.enabled and "Disabled"
			or not route and "Blocked"
			or (vim.b[buf].autopilot_disable or vim.tbl_contains(opts.exclude, ft)) and "Excluded"
			or "Enabled"
	end

	local function status_all(current)
		local rows = { { "Buf", "File", "Filetype", "Status", "Provider", "Model", "Source", "Request" } }
		local widths = {}
		for _, id in ipairs(api.nvim_list_bufs()) do
			local bo = vim.bo[id]
			if api.nvim_buf_is_loaded(id) and bo.buflisted and bo.buftype == "" then
				local path, ft = api.nvim_buf_get_name(id), bo.filetype
				local route, source = runtime.resolve(id, path, ft)
				table.insert(rows, {
					(id == current and "*" or "") .. id,
					path == "" and "[No Name]" or vim.fs.basename(path),
					ft ~= "" and ft or "-",
					buffer_status(id, ft, route),
					route and route.provider or "-",
					route and route.model or "-",
					source,
					request_state(id),
				})
			end
		end
		if #rows == 1 then
			api.nvim_echo({ { "Autopilot: no loaded, listed file buffers" } }, false, {})
			return
		end
		for _, row in ipairs(rows) do
			for i, cell in ipairs(row) do
				row[i] = vim.fn.strtrans(cell)
				widths[i] = math.max(widths[i] or 0, vim.fn.strdisplaywidth(row[i]))
			end
		end
		local lines = { "Autopilot" }
		for _, row in ipairs(rows) do
			for i = 1, #row - 1 do
				row[i] = row[i] .. string.rep(" ", widths[i] - vim.fn.strdisplaywidth(row[i]))
			end
			table.insert(lines, table.concat(row, "  "))
		end
		api.nvim_echo({ { table.concat(lines, "\n") } }, false, {})
	end

	local function status_current(buf, path, ft, route, source)
		local target = vim.uv.fs_realpath(path)
		local secret = path ~= "" and (sensitive(path) or (target and sensitive(target)))
		local status = buffer_status(buf, ft, route)
		local provider = route and route.provider
		local last = runtime.last
		if
			last
			and (
				not route
				or last.provider ~= provider
				or last.model ~= route.model
				or last.mode ~= (route.mode or "auto")
			)
		then
			last = nil
		end
		local mode = route and (route.mode or "auto") or "-"
		if mode == "auto" then
			mode = provider ~= "ollama" and "chat (auto)"
				or last and last.actual and last.actual .. " (auto)"
				or "auto (unknown)"
		end
		local support = require("autopilot.config").fim_providers[provider] and "Unknown" or "N/A"
		if last and type(last.support) == "boolean" then
			support = last.support and "Yes" or "No"
		end
		local lines = { "Autopilot" }
		local function row(label, text)
			table.insert(lines, ("%-16s%s"):format(label, text or "-"))
		end
		row("Status", status)
		row("Provider", provider)
		row("Model", route and route.model)
		row("Model source", source)
		row("Picker scope", opts.model_picker.model_scope)
		row("Filetype", ft ~= "" and ft or "(none)")
		row("Mode", mode)
		row("FIM support", support)
		row("Sensitive file", secret and "Yes" or "No")
		row("Request", request_state(buf))
		row("First text", last and last.first_ms and last.first_ms .. " ms")
		row("Last latency", last and last.ms .. " ms")
		api.nvim_echo({ { table.concat(lines, "\n") } }, true, {})
	end

	return { all = status_all, current = status_current }
end
