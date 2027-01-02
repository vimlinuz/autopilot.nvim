local api = vim.api
local events = {}
local bindings = {}
local cleanup = {}

-- Only copy public metadata. Deliver after the editor transition so callbacks
-- can safely change plugin state, even when triggered from another autocmd.
function events.emit(s, name)
	local data = vim.deepcopy(s.metadata)
	vim.schedule(function()
		api.nvim_exec_autocmds("User", { pattern = "Autopilot" .. name, modeline = false, data = data })
	end)
end

function events.detach()
	for _, stop in ipairs(cleanup) do
		stop()
	end
	cleanup = {}
end

function events.clear()
	pcall(api.nvim_del_augroup_by_name, "AutopilotInline")
	for lhs, fn in pairs(bindings) do
		if vim.fn.maparg(lhs, "i", false, true).callback == fn then
			vim.keymap.del("i", lhs)
		end
	end
	bindings = {}
end

function events.setup(opts, plugin, request)
	local interfaces = opts.completion
	local schedule, visibility = request.schedule, request.visibility
	local group = api.nvim_create_augroup("AutopilotInline", {})
	local function on(names, fn)
		api.nvim_create_autocmd(names, { group = group, callback = fn })
	end
	local function highlight()
		api.nvim_set_hl(0, "AutopilotWaiting", { default = true, link = "Comment" })
		api.nvim_set_hl(0, "AutopilotIndicator", { default = true, link = "NonText" })
		api.nvim_set_hl(0, "AutopilotSpinner", { default = true, link = "Special" })
	end
	highlight()
	on("ColorScheme", highlight)
	on({ "FileType", "InsertEnter", "TextChangedI", "CursorMovedI", "CompleteDone", "BufFilePost" }, schedule)
	on({ "InsertLeave", "BufLeave", "WinLeave" }, plugin.dismiss)
	on({ "CompleteChanged", "TextChangedP" }, schedule)
	if interfaces.blink then
		api.nvim_create_autocmd("User", {
			group = group,
			pattern = { "BlinkCmpMenuOpen", "BlinkCmpMenuClose" },
			callback = function(ev)
				visibility(ev.match == "BlinkCmpMenuOpen")
			end,
		})
	end
	if interfaces.cmp then
		table.insert(cleanup, require("autopilot.completion.cmp")(group, visibility))
	end
	if interfaces.lsp or interfaces.lsp_inline then
		table.insert(cleanup, require("autopilot.completion.lsp")(group, interfaces))
	end
	on("VimLeavePre", plugin.stop)
	if not interfaces.inline then
		return
	end
	for action, lhs in pairs(opts.mappings) do
		if lhs and vim.fn.maparg(lhs, "i") == "" then
			local fn = ({ dismiss = plugin.dismiss, next = plugin.next, prev = plugin.prev })[action]
				or function()
					plugin.accept(action)
				end
			vim.keymap.set("i", lhs, fn, { desc = "Autopilot " .. action })
			bindings[lhs] = fn
		end
	end
end

return events
