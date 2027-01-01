local api = vim.api
local picker = require("autopilot.picker")
local commands = { "model", "models", "mode", "status", "enable", "disable", "toggle", "reset" }
local scopes = { "buffer", "filetype", "global" }
local resets = vim.list_extend(vim.deepcopy(scopes), { "all" })
local modes = { "auto", "chat", "fim" }

local function needs_confirmation(from, to)
	return (from == "ollama" or from == "custom") and to ~= "ollama" and from ~= to
end

local catalog = require("autopilot.catalog")

local function all_models(title, providers, target, get_key, choose, unchanged)
	local remaining, entries, errors = #providers, {}, {}
	for _, provider in ipairs(providers) do
		catalog(target(provider), get_key, function(list, err)
			if err then
				table.insert(errors, err)
			end
			for _, name in ipairs(list) do
				entries[provider .. "  ·  " .. name] = { provider, name }
			end
			remaining = remaining - 1
			if remaining ~= 0 or not unchanged() then
				return
			end
			if #errors > 0 then
				vim.notify("Autopilot: " .. table.concat(errors, ", "), vim.log.levels.WARN)
			end
			local labels = vim.tbl_keys(entries)
			if #labels == 0 then
				return
			end
			table.sort(labels)
			picker.select(title, labels, function(label)
				if label and unchanged() then
					choose(unpack(entries[label]))
				end
			end)
		end, unchanged)
	end
end

return function(opts, get_key, policy, sensitive, dismiss, request_state)
	local runtime = { enabled = true }
	assert(
		type(opts.model_picker) == "table" and vim.tbl_contains(scopes, opts.model_picker.model_scope),
		"model_picker.model_scope must be buffer, filetype or global"
	)
	local default_scope = opts.model_picker.model_scope
	local buffers, filetypes, global = {}, {}, nil
	local revision = 0
	local configured = { [opts.provider] = opts }
	local types = vim.tbl_keys(opts.models_by_filetype)
	table.sort(types)
	for _, ft in ipairs(types) do
		local entry = opts.models_by_filetype[ft]
		if type(entry) == "table" and not configured[entry.provider] then
			configured[entry.provider] = entry
		end
	end
	local providers = vim.tbl_keys(configured)
	table.sort(providers)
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
	local function reset(scope, buf, ft, bang)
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

	local function run(cmd)
		local action, value = unpack(cmd.fargs)
		if not action or (action == "model" and not value) then
			error("Use :Autopilot models to pick a model")
		end
		local buf, path, ft = api.nvim_get_current_buf(), api.nvim_buf_get_name(0), vim.bo.filetype
		if action == "status" and value then
			assert(value == "all" and #cmd.fargs == 2, "Expected :Autopilot status [all]")
			return status_all(buf)
		end
		local route, source = runtime.resolve(buf, path, ft)
		local scoped = action == "models" or action == "reset"
		local scope = scoped and (value or default_scope) or "buffer"
		if scoped then
			assert(vim.tbl_contains(action == "reset" and resets or scopes, scope), "Invalid model scope")
			assert(scope ~= "filetype" or ft ~= "", "Current buffer has no filetype")
		end
		if #cmd.fargs > ((scoped or action == "model" or action == "mode") and 2 or 1) then
			error("Unexpected arguments")
		end
		if action == "enable" or action == "disable" or action == "toggle" then
			runtime.enabled = action == "enable" or (action == "toggle" and not runtime.enabled)
			dismiss()
			vim.notify(runtime.enabled and "Autopilot enabled" or "Autopilot disabled")
			return
		end
		if action == "status" then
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
			local support = provider == "ollama" and "Unknown" or "N/A"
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
			row("Picker scope", default_scope)
			row("Filetype", ft ~= "" and ft or "(none)")
			row("Mode", mode)
			row("FIM support", support)
			row("Sensitive file", secret and "Yes" or "No")
			row("Request", request_state(buf))
			row("Last latency", last and last.ms .. " ms")
			api.nvim_echo({ { table.concat(lines, "\n") } }, true, {})
			return
		end
		if action == "reset" then
			return reset(scope, buf, ft, cmd.bang)
		end
		if not route or source == "Pinned" then
			error("Sensitive file policy blocks runtime changes")
		end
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
		local function target(provider)
			if provider == route.provider then
				return route
			end
			local base = opts.models_by_filetype[ft]
			return type(base) == "table" and base.provider == provider and base or configured[provider]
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
		if action == "models" then
			local label = scope == "filetype" and ("filetype · " .. ft) or scope
			local title = "Autopilot models · " .. label
			all_models(title, providers, target, get_key, function(provider, name)
				if
					(needs_confirmation(route.provider, provider) or (scope ~= "buffer" and provider ~= "ollama"))
					and not cmd.bang
					and vim.fn.confirm(
							"Allow completions (" .. label .. ") to send context to " .. provider .. "?",
							"&Cancel\n&Allow",
							1
						)
						~= 2
				then
					return
				end
				if unchanged() then
					apply(vim.tbl_extend("force", target(provider), { model = name }))
				end
			end, unchanged)
		elseif action == "model" then
			apply(vim.tbl_extend("force", route, { model = value }))
		elseif action == "mode" then
			assert(vim.tbl_contains(modes, value), "Expected auto, fim or chat")
			assert(value ~= "fim" or route.provider == "ollama", "FIM requires Ollama")
			apply(vim.tbl_extend("force", route, { mode = value }))
		else
			error("Unknown Autopilot command")
		end
	end
	runtime.active = true
	local command_opts = {
		nargs = "*",
		bang = true,
		complete = function(lead, line, pos)
			local action = line:sub(1, pos):match("Autopilot!?%s+(%w+)%s+")
			local list = not action and commands
				or action == "status" and { "all" }
				or action == "mode" and modes
				or action == "models" and scopes
				or action == "reset" and resets
				or {}
			return vim.tbl_filter(function(item)
				return vim.startswith(item, lead)
			end, list)
		end,
	}
	api.nvim_create_user_command("Autopilot", run, command_opts)
	return runtime
end
