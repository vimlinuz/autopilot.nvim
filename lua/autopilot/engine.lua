local M = {}
local job, waiting, pending

function M.environment(local_enabled)
	local env = { PATH = vim.env.PATH, SSL_CERT_FILE = vim.env.SSL_CERT_FILE }
	if not local_enabled then
		return env
	end
	for _, name in ipairs({
		"HOME",
		"USERPROFILE",
		"APPDATA",
		"LOCALAPPDATA",
		"XDG_CONFIG_HOME",
		"XDG_DATA_HOME",
		"XDG_STATE_HOME",
		"XDG_CACHE_HOME",
		"TMPDIR",
		"TEMP",
		"SystemRoot",
	}) do
		env[name] = vim.env[name]
	end
	return env
end

local greeting = "autopilot 1"
local incompatible = "engine protocol 1 required. Update your configured binary or PATH engine, or run :AutopilotUpdate"

function M.compatible(binary)
	local ok, result = pcall(function()
		return vim.system(
			{ binary, "--handshake" },
			{ stdin = "", text = true, clear_env = true, env = M.environment(false) }
		)
			:wait(2000)
	end)
	return ok and result.code == 0 and vim.trim(result.stdout or "") == greeting
end

function M.start(binary, receive, on_exit, local_enabled)
	if job then
		return true
	end
	local partial = ""
	local function fail(reason)
		M.stop()
		on_exit(reason)
	end
	local function line(text)
		if not waiting then
			receive(text)
		elseif text ~= greeting then
			fail(incompatible)
		else
			waiting = false
			local payload = pending
			pending = nil
			if payload and not M.send(payload) then
				fail("cannot contact engine")
			end
		end
	end
	local ok, id = pcall(vim.fn.jobstart, { binary, "--handshake" }, {
		clear_env = true,
		env = M.environment(local_enabled),
		on_stdout = function(channel, data)
			if channel ~= job then
				return
			end
			for i, chunk in ipairs(data) do
				if i > 1 then
					line(partial)
					if channel ~= job then
						return
					end
					partial = ""
				end
				partial = partial .. chunk
			end
		end,
		on_exit = function(channel)
			if channel == job then
				local reason = waiting and incompatible or nil
				job, waiting, pending = nil, nil, nil
				on_exit(reason)
			end
		end,
	})
	if not ok or id <= 0 then
		return false
	end
	job, waiting = id, true
	vim.defer_fn(function()
		if job == id and waiting then
			fail(incompatible)
		end
	end, 2000)
	return true
end

function M.send(payload)
	if waiting then
		pending = payload
		return true
	end
	local sent, count = pcall(vim.fn.chansend, job, payload .. "\n")
	return sent and count ~= 0
end

function M.cancel(id)
	if waiting then
		pending = nil
	elseif job then
		M.send(vim.json.encode({ cancel = id }))
	end
end

function M.stop()
	if job then
		pcall(vim.fn.chanclose, job, "stdin")
		job, waiting, pending = nil, nil, nil
	end
end

return M
