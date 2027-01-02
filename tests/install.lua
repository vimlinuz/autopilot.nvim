-- luacheck: globals vim.system vim.env
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local fn = vim.fn
local data = fn.tempname()
vim.env.XDG_DATA_HOME = data
vim.cmd("runtime plugin/autopilot.lua")
local installer = require("autopilot.install")
local executable = fn.executable
local on_path = false
rawset(fn, "executable", function(file)
	if file == "autopilot-nvim" then
		return on_path and 1 or 0
	end
	return executable(file)
end)
local path = installer.resolve()
assert(vim.startswith(path, data .. "/"))
local dir = fn.fnamemodify(path, ":h")
local opts = { binary = "autopilot-nvim", auto_install = false, auto_update = false }
local system = vim.system
local downloads, corrupt = 0, true
vim.system = function(args, options, done)
	if args[1] ~= "curl" then
		return system(args, options, done)
	end
	downloads = downloads + 1
	local file = args[#args - 4]
	assert(args[#args]:find("/v" .. installer.version .. "/" .. installer.asset .. ".sha256", 1, true))
	fn.writefile({ "engine" }, file, "b")
	local result = { code = 0, stdout = fn.sha256(corrupt and "wrong" or "engine") }
	if done then
		done(result)
	else
		return {
			wait = function()
				return result
			end,
		}
	end
end

installer.setup({ binary = "/custom/engine", auto_install = true })
assert(installer.resolve() == "/custom/engine")
on_path = true
installer.setup({ binary = opts.binary, auto_install = true })
assert(installer.resolve() == opts.binary)
on_path = false
installer.setup(opts)
assert(downloads == 0)
local ok, err = pcall(vim.cmd, "AutopilotInstall")
assert(not ok and tostring(err):find("SHA-256", 1, true), tostring(err))
assert(#fn.readdir(dir) == 0)
corrupt = false
opts.auto_install = true
installer.setup(opts)
installer.setup(opts)
assert(vim.wait(2000, function()
	return not installer.busy
end))
assert(executable(path) == 1 and downloads == 2)
vim.cmd("AutopilotInstall")
assert(downloads == 2)
local old = dir .. "/autopilot-nvim-v0.0.1"
assert(fn.rename(path, old) == 0)
installer.setup(opts)
assert(downloads == 2)
opts.auto_update = true
installer.setup(opts)
assert(vim.wait(2000, function()
	return not installer.busy
end))
assert(executable(path) == 1 and downloads == 3)
vim.cmd("AutopilotUpdate")
assert(downloads == 3)
fn.writefile({ "untouched" }, dir .. "/other")
fn.writefile({ "backup" }, old .. ".bak")
vim.cmd("AutopilotUninstall")
assert(#fn.readdir(dir) == 2 and fn.filereadable(old .. ".bak") == 1 and fn.filereadable(dir .. "/other") == 1)
fn.delete(data, "rf")
print("installer tests passed")
