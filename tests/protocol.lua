vim.opt.runtimepath:prepend(vim.fn.getcwd())
local engine = require("autopilot.engine")
local binary = vim.fn.getcwd() .. "/result/bin/autopilot-nvim"
assert(engine.compatible(binary))
local reason, reply
local function exited(message)
	reason = message
end
assert(engine.start(binary, function(line)
	reply = vim.json.decode(line)
end, exited))
assert(engine.send(vim.json.encode({ id = 12 })))
assert(
	vim.wait(3000, function()
		return reply ~= nil
	end),
	reason or "engine did not reply"
)
assert(reply.error and not reason)
engine.stop()

local callbacks, sent, timer
local channel = 0
rawset(vim.fn, "jobstart", function(args, options)
	assert(args[2] == "--handshake")
	callbacks = options
	channel = channel + 1
	return channel
end)
rawset(vim.fn, "chanclose", function() end)
rawset(vim.fn, "chansend", function(_, data)
	sent = data
	return #data
end)
rawset(vim, "defer_fn", function(fn)
	timer = fn
end)
local function start()
	reason = nil
	assert(engine.start("test", error, exited))
	assert(engine.send("private"))
	assert(not sent)
end
start()
callbacks.on_stdout(channel, { "autopilot 2", "" })
assert(reason:match("protocol") and not sent)
start()
timer()
assert(reason:match("protocol") and not sent)
start()
engine.cancel(12)
callbacks.on_stdout(channel, { "auto" })
callbacks.on_stdout(channel, { "pilot 1", "" })
assert(not sent and not reason)
assert(engine.send("next") and sent == "next\n")
engine.stop()
print("protocol tests passed")
