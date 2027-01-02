local api = vim.api
local config = require("autopilot.config")
local request = require("autopilot.request")
local M = {
	accept = request.accept,
	dismiss = request.dismiss,
	next = request.next,
	prev = request.prev,
	_enabled = request._enabled,
	_complete = request._complete,
}

local runtime
local bindings = {}
local cleanup = {}
function M.stop()
	for _, stop in ipairs(cleanup) do
		stop()
	end
	cleanup = {}
	if runtime then
		runtime.active = false
		runtime = nil
		api.nvim_del_augroup_by_name("AutopilotRuntime")
		api.nvim_del_user_command("Autopilot")
	end
	request.stop()
	pcall(api.nvim_del_augroup_by_name, "AutopilotInline")
	for lhs, fn in pairs(bindings) do
		if vim.fn.maparg(lhs, "i", false, true).callback == fn then
			vim.keymap.del("i", lhs)
		end
	end
	bindings = {}
end

function M.setup(settings)
	M.stop()
	local opts, file_policy, sensitive = config.resolve(settings, request.warn)
	runtime = require("autopilot.runtime")(opts, config.get_key, file_policy, sensitive, M.dismiss, request.status)
	request.setup(opts, runtime, file_policy)
	local interfaces = opts.completion
	local schedule, visibility = request.schedule, request.visibility
	local group = api.nvim_create_augroup("AutopilotInline", {})
	local function on(events, fn)
		api.nvim_create_autocmd(events, { group = group, callback = fn })
	end
	local function highlight()
		api.nvim_set_hl(0, "AutopilotWaiting", { default = true, link = "Comment" })
		api.nvim_set_hl(0, "AutopilotIndicator", { default = true, link = "NonText" })
		api.nvim_set_hl(0, "AutopilotSpinner", { default = true, link = "Special" })
	end
	highlight()
	on("ColorScheme", highlight)
	on({ "FileType", "InsertEnter", "TextChangedI", "CursorMovedI", "CompleteDone", "BufFilePost" }, schedule)
	on({ "InsertLeave", "BufLeave", "WinLeave" }, M.dismiss)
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
	on("VimLeavePre", M.stop)
	if not interfaces.inline then
		return
	end
	for action, lhs in pairs(opts.mappings) do
		if lhs and vim.fn.maparg(lhs, "i") == "" then
			local fn = ({ dismiss = M.dismiss, next = M.next, prev = M.prev })[action]
				or function()
					M.accept(action)
				end
			vim.keymap.set("i", lhs, fn, { desc = "Autopilot " .. action })
			bindings[lhs] = fn
		end
	end
end

return M
