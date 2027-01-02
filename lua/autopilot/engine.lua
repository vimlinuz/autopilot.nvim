local M = {}
local job

function M.start(binary, receive, on_exit)
	if job then
		return true
	end
	local partial = ""
	local ok, id = pcall(vim.fn.jobstart, { binary }, {
		clear_env = true,
		env = { PATH = vim.env.PATH, SSL_CERT_FILE = vim.env.SSL_CERT_FILE },
		on_stdout = function(channel, data)
			if channel ~= job then
				return
			end
			for i, chunk in ipairs(data) do
				if i > 1 then
					receive(partial)
					partial = ""
				end
				partial = partial .. chunk
			end
		end,
		on_exit = function(channel)
			if channel == job then
				job = nil
				on_exit()
			end
		end,
	})
	if not ok or id <= 0 then
		return false
	end
	job = id
	return true
end

function M.send(payload)
	local sent, count = pcall(vim.fn.chansend, job, payload .. "\n")
	return sent and count ~= 0
end

function M.cancel(id)
	if job then
		M.send(vim.json.encode({ cancel = id }))
	end
end

function M.stop()
	if job then
		pcall(vim.fn.chanclose, job, "stdin")
		job = nil
	end
end

return M
