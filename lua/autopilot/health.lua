local M = {}
function M.check()
	local install = require("autopilot.install")
	local health = vim.health
	health.start("Autopilot")
	local binary = install.resolve()
	if vim.fn.executable(binary) == 1 then
		health.ok("Engine: " .. vim.fn.exepath(binary))
		if require("autopilot.engine").compatible(binary) then
			health.ok("Engine protocol 1")
		else
			health.error(
				"Engine protocol 1 required",
				"Update your configured binary, PATH engine or managed installation."
			)
		end
	else
		health.error("Missing engine: " .. binary, "Run :AutopilotInstall or check your binary setting.")
	end
	if install.asset and install.version then
		health.info("Managed release v" .. install.version .. " / " .. install.asset)
	else
		health.warn("No managed release available. Use Cargo or configure binary.")
	end
	if vim.fn.executable("curl") == 1 then
		local version = vim.fn.system({ "curl", "-q", "--version" }):match("curl ([%d%.]+)")
		if version and vim.version.ge(version, "8.4.0") then
			health.ok("curl " .. version)
			return
		end
	end
	health.error("Install curl 8.4 or newer on PATH.")
end
return M
