-- luacheck: globals vim.bo vim.system vim.fn
vim.opt.runtimepath:prepend(vim.fn.getcwd())
rawset(vim.fn, "executable", function()
	return 1
end)
local ap = require("autopilot")
local function check(pattern)
	local output = vim.fn.execute("Autopilot status")
	assert(output:match(pattern), output)
end
local function reject(command)
	assert(not pcall(vim.cmd, command), command)
end
local config = {
	model = "default",
	models_by_filetype = {
		markdown = "writer",
		python = {
			provider = "openai",
			model = "api",
			api_key = function()
				return "test-secret"
			end,
		},
	},
}
ap.setup(config)
local source = vim.api.nvim_get_current_buf()
local function choose(row)
	assert(vim.bo.buftype == "nofile" and not vim.bo.modifiable)
	vim.api.nvim_win_set_cursor(0, { row, 0 })
	vim.fn.maparg("<CR>", "n", false, true).callback()
end
vim.bo.filetype = "markdown"
check("Model%s+writer")
vim.cmd("Autopilot model qwen2.5-coder:7b")
vim.cmd("Autopilot mode fim")
check("Mode%s+fim")
reject("Autopilot provider openai demo")
check("Provider%s+ollama")
reject("Autopilot provider")
reject("Autopilot provider openai")
reject("Autopilot! provider openai demo")
assert(not vim.tbl_contains(vim.fn.getcompletion("Autopilot ", "cmdline"), "provider"))
vim.cmd("Autopilot reset")
check("Model%s+writer")
vim.cmd("Autopilot disable")
check("Status%s+Disabled")
vim.cmd("Autopilot toggle")
check("Status%s+Enabled")
local system = vim.system
vim.system = function(args, _, done)
	if args[#args] == "https://api.openai.com/v1/models" then
		return done({ code = 0, stdout = '{"data":[{"id":"api"}]}' })
	end
	assert(args[#args] == "http://127.0.0.1:11434/api/tags")
	done({ code = 0, stdout = '{"models":[{"name":"local"},{"name":"demo:cloud"}]}' })
end
for _, command in ipairs({ "Autopilot", "AutoPilot", "Autopilot model", "AutoPilot models", "Autopilot picker" }) do
	reject(command)
end
vim.bo.filetype = "python"
vim.cmd("Autopilot models")
assert(vim.wait(500, function()
	return vim.api.nvim_get_current_buf() ~= source
end))
assert(vim.api.nvim_buf_line_count(0) == 2 and vim.api.nvim_get_current_line():match("ollama.*local$"))
assert(vim.api.nvim_buf_get_lines(0, 1, 2, false)[1]:match("openai.*api$"))
choose(1)
assert(vim.api.nvim_get_current_buf() == source)
check("Model%s+local")
reject("Autopilot reset")
vim.cmd("Autopilot! reset")
check("Model%s+api")
check("Mode%s+chat %(auto%)")
reject("Autopilot mode fim")
vim.bo.filetype = "rust"
vim.cmd("Autopilot model local")
local confirm = vim.fn.confirm
vim.fn.confirm = function()
	return 2
end
local requests = 0
vim.system = function(args, options, done)
	assert(args[#args] == "https://api.openai.com/v1/models")
	assert(options.stdin == "Authorization: Bearer test-secret\n")
	assert(not table.concat(args, " "):find("test-secret", 1, true))
	requests = requests + 1
	done({ code = 0, stdout = '{"data":[{"id":"second"},{"id":"first"}]}' })
end
local function wait_models(pattern)
	assert(vim.wait(500, function()
		return vim.api.nvim_get_current_buf() ~= source
	end))
	assert(vim.api.nvim_get_current_line():match(pattern or "first$"))
end
local remote = vim.system
vim.system = function(args, options, done)
	if args[#args]:match("/api/tags$") then
		done({ code = 0, stdout = '{"models":[{"name":"first"}]}' })
	else
		remote(args, options, done)
	end
end
vim.cmd("Autopilot models")
wait_models()
vim.fn.maparg("q", "n", false, true).callback()
check("Model%s+local")
vim.cmd("Autopilot models")
wait_models()
choose(2)
check("Provider%s+openai")
check("Model%s+first")
vim.cmd("Autopilot models")
wait_models()
choose(3)
check("Model%s+second")
assert(requests == 3)
vim.cmd("new")
vim.bo.filetype = "rust"
check("Model%s+default")
vim.cmd("close")
check("Model%s+second")
vim.cmd("Autopilot reset")
vim.cmd("Autopilot model local")
for _, answer in ipairs({ 1, 2 }) do
	vim.fn.confirm = function()
		return answer
	end
	vim.cmd("Autopilot models")
	wait_models()
	assert(vim.api.nvim_buf_line_count(0) == 3)
	assert(vim.api.nvim_get_current_line():match("ollama.*first"))
	choose(2)
	check(answer == 1 and "Model%s+local" or "Provider%s+openai")
end
vim.cmd("Autopilot reset")
vim.cmd("Autopilot model local")
local function pick(scope, row)
	vim.cmd("Autopilot models" .. scope)
	wait_models()
	choose(row)
end
assert(vim.tbl_contains(vim.fn.getcompletion("Autopilot models ", "cmdline"), "filetype"))
assert(vim.tbl_contains(vim.fn.getcompletion("Autopilot reset ", "cmdline"), "all"))
reject("Autopilot models all")
reject("Autopilot reset bad")
pick(" global", 3)
check("Model%s+local")
reject("Autopilot reset buffer")
vim.cmd("Autopilot! reset buffer")
check("Model%s+second")
check("Model source%s+Global")
pick(" filetype", 1)
vim.cmd("new")
vim.bo.filetype = "rust"
check("Model source%s+Filetype")
vim.bo.filetype = "markdown"
check("Model%s+second")
vim.api.nvim_buf_set_name(0, vim.fn.getcwd() .. "/private/.env")
check("Status%s+Blocked")
assert(vim.tbl_contains(vim.fn.getcompletion("Autopilot status ", "cmdline"), "all"))
reject("Autopilot status buffer")
reject("Autopilot status all extra")
local hidden = vim.api.nvim_create_buf(true, false)
vim.api.nvim_buf_set_name(hidden, vim.fn.getcwd() .. "/README.md")
vim.bo[hidden].filetype = "markdown"
vim.api.nvim_buf_set_var(hidden, "autopilot_disable", true)
local before = requests
local overview = vim.fn.execute("Autopilot status all")
assert(overview:match("%*%d+%s+%.env%s+markdown%s+Blocked%s+%-%s+%-%s+Blocked"), overview)
assert(overview:match("rust%s+Enabled%s+ollama%s+first%s+Filetype"), overview)
assert(overview:match("README%.md%s+markdown%s+Excluded%s+openai%s+second%s+Global"), overview)
assert(requests == before)
vim.api.nvim_buf_delete(hidden, { force = true })
vim.cmd("close")
reject("Autopilot reset filetype")
check("Model source%s+Filetype")
vim.cmd("Autopilot! reset filetype")
check("Model source%s+Global")
vim.cmd("Autopilot reset all")
check("Model%s+default")
config.model_picker = { model_scope = "invalid" }
assert(not pcall(ap.setup, config))
for _, scope in ipairs({ "filetype", "global" }) do
	config.model_picker.model_scope = scope
	ap.setup(config)
	check("Picker scope%s+" .. scope)
	pick("", 1)
	check("Model%s+first")
	if scope == "global" then
		reject("Autopilot reset")
		reject("Autopilot reset all")
		vim.cmd("Autopilot! reset")
	else
		vim.cmd("Autopilot reset")
	end
	check("Model%s+default")
end
vim.bo.filetype = ""
reject("Autopilot models filetype")
reject("Autopilot reset filetype")
vim.bo.filetype = "rust"
config.model_picker = nil
ap.setup(config)
vim.cmd("Autopilot model local")
vim.fn.confirm = confirm
vim.system = system
vim.cmd("new")
check("Model%s+default")
vim.cmd("close")
check("Model%s+local")
vim.api.nvim_buf_set_name(0, vim.fn.getcwd() .. "/.env")
check("Status%s+Blocked")
reject("AutoPilot")
reject("Autopilot models")
config.allow_sensitive_files = { ollama_model = "private" }
ap.setup(config)
check("Sensitive file%s+Yes")
check("Model%s+private")
reject("Autopilot! models")
reject("Autopilot model other")
vim.api.nvim_buf_set_name(0, vim.fn.getcwd() .. "/demo.rs")
ap.setup({
	model = "default",
	models_by_filetype = {
		rust = {
			provider = "custom",
			endpoint = "http://127.0.0.1:8012/v1/completions",
			model = "coder",
			mode = "fim",
			api_key = function()
				return "test-secret"
			end,
		},
	},
})
check("Provider%s+custom")
check("Mode%s+fim")
check("FIM support%s+Unknown")
vim.cmd("Autopilot mode auto")
check("Mode%s+chat %(auto%)")
vim.cmd("Autopilot mode fim")
check("Mode%s+fim")
ap.stop()
assert(vim.fn.exists(":Autopilot") == 0)

vim.fn.setenv("OPENCODE_API_KEY", "test-secret")
for provider, path in pairs({ opencode = "v1/models", ["opencode-go"] = "go/v1/models" }) do
	ap.setup({ provider = provider, model = "demo", options = { max_tokens = 42 } })
	check("Provider%s+" .. vim.pesc(provider))
	reject("Autopilot mode fim")
	vim.system = function(args, options, done)
		assert(args[#args] == "https://opencode.ai/inference/" .. path)
		assert(options.stdin == "Authorization: Bearer test-secret\n")
		done({
			code = 0,
			stdout = vim.json.encode({
				data = {
					{ id = "first", type = "chat" },
					{ id = "image", type = "image" },
					{ id = "big-pickle" },
					{ id = "demo-free" },
				},
			}),
		})
	end
	vim.cmd("Autopilot models")
	wait_models()
	assert(vim.api.nvim_buf_line_count(0) == 1)
	choose(1)
	check("Model%s+first")
	vim.system = system
	ap.stop()
end

local local_route = {
	provider = "opencode-local",
	model = "opencode/big-pickle",
	api_key = function()
		error("local routes should skip key lookup")
	end,
}
assert(select(2, require("autopilot.config").get_key(local_route)) == nil)
ap.setup(vim.tbl_extend("force", local_route, { models_by_filetype = { lua = local_route } }))
check("Provider%s+opencode%-local")
reject("Autopilot mode fim")
vim.system = function(args, _, done)
	assert(vim.deep_equal(args, { "opencode", "--standalone", "models" }))
	done({ code = 0, stdout = "opencode/demo-free\nopencode/big-pickle\nnoise\n" })
end
vim.cmd("Autopilot models")
wait_models("opencode/big%-pickle$")
assert(vim.api.nvim_buf_line_count(0) == 2)
choose(2)
check("Model%s+opencode/demo%-free")
vim.system = system
ap.stop()

for _, provider in ipairs({ "mistral", "deepseek" }) do
	ap.setup({ provider = provider, model = "demo", mode = "fim", options = { max_tokens = 32 } })
	check("Provider%s+" .. provider)
	check("FIM support%s+Unknown")
	vim.cmd("Autopilot mode chat")
	vim.cmd("Autopilot mode fim")
	check("Mode%s+fim")
	ap.stop()
end

do
	local resolve = require("autopilot.config").resolve
	for _, invalid in ipairs({
		{ debounce_ms = -1 },
		{ adaptive_debounce = { slow_ms = 0.5 } },
		{ provider_throttle_ms = { ollama = -1 } },
		{ provider_throttle_ms = { typo = 500 } },
	}) do
		assert(not pcall(resolve, invalid))
	end
	local opts = resolve({
		model = "demo",
		adaptive_debounce = { enabled = true, trigger_ms = 95 },
		provider_throttle_ms = { ollama = 0, ["opencode-local"] = 250 },
	})
	local timing = require("autopilot.timing").new(opts)
	local delay = timing.debounce
	assert(delay(1, 0, 1, 0, "", 0) == 350)
	assert(delay(1, 1, 1, 1, "a", 10) == 150)
	assert(delay(1, 2, 1, 2, "ab", 100) == 350)
	assert(delay(1, 3, 1, 3, "abc", 300) == 150)
	assert(delay(1, 4, 1, 4, "abc=", 310) == 95)
	assert(delay(1, 4, 1, 4, "abc=", 315) == 95)
	assert(delay(1, 5, 1, 5, "abc=()", 320) == 95)
	assert(delay(1, 6, 2, 2, "  ", 330) == 75)
	assert(delay(1, 6, 2, 1, "  ", 340) == 350)
	timing.reset()
	assert(delay(1, 7, 2, 2, " (", 350) == 350)
	timing.sent("openai", 10)
	timing.sent("ollama", 20)
	timing.sent("opencode-local", 30)
	assert(timing.deadline("ollama") == 20)
	assert(timing.deadline("opencode-local") == 280)
	assert(timing.deadline("groq") == 1010)
	assert(timing.deadline("openai") == 1010)
end
