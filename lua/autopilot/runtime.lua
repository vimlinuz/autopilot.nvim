local api = vim.api
local function needs_confirmation(from, to)
	return (from == "ollama" or from == "custom") and to ~= "ollama" and from ~= to
end

return function(opts, get_key, policy, sensitive, dismiss, request_state)
	local runtime = { enabled = true }
	local buffers, filetypes, global = {}, {}, nil
	local revision = 0
	local types = vim.tbl_keys(opts.models_by_filetype)
	table.sort(types)
	local group = api.nvim_create_augroup("AutopilotRuntime", {})
	api.nvim_create_autocmd({ "BufWipeout", "BufFilePost", "FileType" }, {
		group = group,
		callback = function(event)
			buffers[event.buf] = nil
		end,
	})

	local function baseline(ft)
		local route = opts.models_by_filetype[ft]
		if type(route) == "string" then
			return vim.tbl_extend("force", opts, { model = route }), "Configured"
		end
		return route or opts, "Configured"
	end

	function runtime.resolve(buf, path, ft)
		local allowed, pin = policy(path)
		if not allowed then
			return nil, "Blocked"
		end
		if pin then
			return pin, "Pinned"
		end
		local entry = buffers[buf]
		if entry and entry.path == path and entry.ft == ft then
			return entry.route, "Buffer"
		end
		if filetypes[ft] then
			return filetypes[ft], "Filetype"
		end
		if global then
			return global, "Global"
		end
		return baseline(ft)
	end

	-- Check the routes exposed by a reset, including filetypes with no open buffer.
	function runtime.reset(scope, buf, ft, bang)
		local all = scope == "all"
		local function check(old, fallback)
			if old and not bang and needs_confirmation(old.provider, fallback.provider) then
				error("Use :Autopilot! reset " .. scope .. " to restore an API route")
			end
		end
		if all then
			for _, entry in pairs(buffers) do
				check(entry.route, baseline(entry.ft))
			end
			for kind, route in pairs(filetypes) do
				check(route, baseline(kind))
			end
		elseif scope == "buffer" then
			check(buffers[buf] and buffers[buf].route, filetypes[ft] or global or baseline(ft))
		elseif scope == "filetype" then
			check(filetypes[ft], global or baseline(ft))
		end
		if global and (all or scope == "global") then
			check(global, opts)
			for _, kind in ipairs(types) do
				if all or not filetypes[kind] then
					check(global, baseline(kind))
				end
			end
		end
		if all then
			buffers, filetypes, global = {}, {}, nil
		elseif scope == "buffer" then
			buffers[buf] = nil
		elseif scope == "filetype" then
			filetypes[ft] = nil
		else
			global = nil
		end
		revision = revision + 1
		dismiss()
	end

	-- Guard asynchronous picker results against buffer and route changes.
	function runtime.begin_change(buf, path, ft, source, scope)
		local previous, started = buffers[buf], revision
		local function unchanged()
			return runtime.active
				and buf == api.nvim_get_current_buf()
				and path == api.nvim_buf_get_name(0)
				and ft == vim.bo.filetype
				and revision == started
				and buffers[buf] == previous
				and select(2, runtime.resolve(buf, path, ft)) == source
		end
		local function apply(next_route)
			assert(type(next_route.model) == "string" and next_route.model:find("%S"), "Specify a model")
			assert(
				next_route.provider ~= "ollama" or not next_route.model:lower():find("cloud", 1, true),
				"Select a local Ollama model"
			)
			dismiss()
			revision = revision + 1
			if scope == "global" then
				global = next_route
			elseif scope == "filetype" then
				filetypes[ft] = next_route
			else
				buffers[buf] = { path = path, ft = ft, route = next_route }
			end
		end

		return unchanged, apply
	end

	runtime.needs_confirmation = needs_confirmation
	runtime.active = true
	local status = require("autopilot.status")(opts, runtime, sensitive, request_state)
	require("autopilot.commands")(opts, runtime, get_key, dismiss, status, types)
	return runtime
end
