local fn, uv = vim.fn, vim.uv
local M = {}
local name = "autopilot-nvim"
local opts = { binary = name }
local system = uv.os_uname()
local windows = system.sysname == "Windows_NT"
local root = fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local manifest = io.open(root .. "/Cargo.toml", "r")
if manifest then
	M.version = manifest:read("*a"):match('\nversion%s*=%s*"([%w%.%-]+)"')
	manifest:close()
end
local dir = fn.stdpath("data") .. "/autopilot/bin"
local suffix = windows and ".exe" or ""
local prefix = name .. "-v"
local path = M.version and (dir .. "/" .. prefix .. M.version .. suffix)

local function asset()
	local os = ({ Linux = "linux", Darwin = "macos", Windows_NT = "windows" })[system.sysname]
	local arch = ({ amd64 = "x86_64", x86_64 = "x86_64", arm64 = "aarch64", aarch64 = "aarch64" })[system.machine:lower()]
	if os and arch and (not windows or arch == "x86_64") then
		return name .. "-" .. os .. "-" .. arch .. suffix
	end
end
M.asset = asset()

local function external()
	return opts.binary ~= name or fn.executable(name) == 1
end

function M.resolve()
	if external() or not path then
		return opts.binary
	end
	return path
end

local function managed()
	local files = {}
	if uv.fs_stat(dir) then
		for file, kind in vim.fs.dir(dir) do
			local stem = windows and file:gsub("%.exe$", "") or file
			if
				kind == "file"
				and (stem:match("^autopilot%-nvim%-v%d+%.%d+%.%d+$") or file == prefix .. (M.version or "") .. suffix)
			then
				table.insert(files, dir .. "/" .. file)
			end
		end
	end
	return files
end

local function verify(file, expected)
	local cmd
	if windows then
		cmd = {
			"powershell.exe",
			"-NoProfile",
			"-NonInteractive",
			"-Command",
			"(Get-FileHash -Algorithm SHA256 -LiteralPath '" .. file:gsub("'", "''") .. "').Hash",
		}
	elseif fn.executable("sha256sum") == 1 then
		cmd = { "sha256sum", file }
	else
		cmd = { "shasum", "-a", "256", file }
	end
	local result = vim.system(cmd):wait(10000)
	local hash = (result.stdout or ""):match("^(%x+)")
	assert(
		result.code == 0 and hash and #hash == 64 and hash:lower() == vim.trim(expected):lower(),
		"SHA-256 verification failed"
	)
end

local function download(background)
	assert(path, "Cannot read the plugin version from Cargo.toml")
	assert(M.asset, "No prebuilt engine for this platform")
	assert(fn.executable("curl") == 1, "Install curl 8.4+")
	fn.mkdir(dir, "p", 448)
	local tmp = assert(uv.fs_mkdtemp(dir .. "/download-XXXXXX"))
	local file = tmp .. "/" .. M.asset
	local url = "https://github.com/vimlinuz/autopilot.nvim/releases/download/v" .. M.version .. "/" .. M.asset
	local function finish(result)
		local ok, err = pcall(function()
			assert(result.code == 0, "Download failed for " .. url .. " " .. (result.stderr or ""))
			verify(file, result.stdout)
			if not windows then
				assert(uv.fs_chmod(file, 448))
			end
			assert(uv.fs_rename(file, path))
		end)
		fn.delete(tmp, "rf")
		M.busy = false
		if not ok then
			local message = "Autopilot: "
				.. err
				.. "\nRetry :AutopilotInstall or run cargo install --locked autopilot-nvim"
			if background then
				vim.notify(message, vim.log.levels.ERROR)
				return
			end
			error(message)
		end
		vim.notify("Installed Autopilot engine " .. M.version)
	end
	M.busy = true
	local ok, process = pcall(vim.system, {
		"curl",
		"-q",
		"-fsSL",
		"--proto",
		"=https",
		"--proto-redir",
		"=https",
		"--fail-early",
		"--max-time",
		"45",
		"-o",
		file,
		url,
		"-o",
		"-",
		url .. ".sha256",
	}, {}, background and vim.schedule_wrap(finish) or nil)
	if not ok then
		finish({ code = 1, stderr = tostring(process) })
	elseif not background then
		finish(process:wait(95000))
	end
end

function M.command(action)
	if M.busy then
		assert(
			vim.wait(105000, function()
				return not M.busy
			end),
			"Autopilot installation timed out"
		)
		if action ~= "Uninstall" then
			assert(path and fn.executable(path) == 1, "Autopilot installation failed. Check :messages")
			return
		end
	end
	if action == "Uninstall" then
		if not external() then
			require("autopilot.engine").stop()
		end
		for _, file in ipairs(managed()) do
			assert(uv.fs_unlink(file))
		end
		return
	end
	if external() or (path and fn.executable(path) == 1) then
		vim.notify("Autopilot is configured to use " .. M.resolve())
		return
	end
	download(false)
end

function M.setup(options)
	opts = options
	if M.busy or external() or (path and fn.executable(path) == 1) then
		return
	end
	local updating = #managed() > 0
	if (updating and opts.auto_update) or (not updating and opts.auto_install) then
		local ok, err = pcall(download, true)
		if not ok then
			vim.notify("Autopilot: " .. err .. ". Try cargo install --locked autopilot-nvim", vim.log.levels.WARN)
		end
	end
end

return M
