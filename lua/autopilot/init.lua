local events = require("autopilot.events")
local config = require("autopilot.config")
local request = require("autopilot.request")
local M = {
	accept = request.accept,
	trigger = request.trigger,
	dismiss = request.dismiss,
	next = request.next,
	prev = request.prev,
	_enabled = request._enabled,
	_complete = request._complete,
}

local runtime

function M.stop()
	events.detach()
	if runtime then
		runtime.active = false
		runtime = nil
		vim.api.nvim_del_augroup_by_name("AutopilotRuntime")
		vim.api.nvim_del_user_command("Autopilot")
	end
	request.stop()
	events.clear()
end

function M.setup(settings)
	M.stop()
	local opts, file_policy, sensitive = config.resolve(settings, request.warn)
	runtime = require("autopilot.runtime")(opts, config.get_key, file_policy, sensitive, M.dismiss, request.status)
	require("autopilot.install").setup(opts)
	request.setup(opts, runtime, file_policy)
	events.setup(opts, M, request)
end

return M
