local api = vim.api
local picker = require("autopilot.picker")
local commands = { "model", "models", "mode", "status", "enable", "disable", "toggle", "reset" }
local scopes = require("autopilot.config").scopes
local resets = vim.list_extend(vim.deepcopy(scopes), { "all" })
local modes = { "auto", "chat", "fim" }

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

return function(opts, runtime, get_key, dismiss, status, types)
	local default_scope = opts.model_picker.model_scope
	local configured = { [opts.provider] = opts }
	for _, ft in ipairs(types) do
		local entry = opts.models_by_filetype[ft]
		if type(entry) == "table" and not configured[entry.provider] then
			configured[entry.provider] = entry
		end
	end
	local providers = vim.tbl_keys(configured)
	table.sort(providers)
	local function run(cmd)
		local action, value = unpack(cmd.fargs)
		if not action or (action == "model" and not value) then
			error("Use :Autopilot models to pick a model")
		end
		local buf, path, ft = api.nvim_get_current_buf(), api.nvim_buf_get_name(0), vim.bo.filetype
		if action == "status" and value then
			assert(value == "all" and #cmd.fargs == 2, "Expected :Autopilot status [all]")
			return status.all(buf)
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
			return status.current(buf, path, ft, route, source)
		end
		if action == "reset" then
			return runtime.reset(scope, buf, ft, cmd.bang)
		end
		if not route or source == "Pinned" then
			error("Sensitive file policy blocks runtime changes")
		end
		local unchanged, apply = runtime.begin_change(buf, path, ft, source, scope)
		local function target(provider)
			if provider == route.provider then
				return route
			end
			local base = opts.models_by_filetype[ft]
			return type(base) == "table" and base.provider == provider and base or configured[provider]
		end
		if action == "models" then
			local label = scope == "filetype" and ("filetype · " .. ft) or scope
			local title = "Autopilot models · " .. label
			all_models(title, providers, target, get_key, function(provider, name)
				if
					(
						runtime.needs_confirmation(route.provider, provider)
						or (scope ~= "buffer" and provider ~= "ollama")
					)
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
end
