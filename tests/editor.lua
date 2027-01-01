vim.opt.runtimepath:prepend(vim.fn.getcwd())
local ap = require("autopilot")
local api = vim.api
local config = {
	binary = vim.fn.getcwd() .. "/result/bin/autopilot-nvim",
	provider = "custom",
	endpoint = vim.env.MOCK,
	api_key = function()
		return "synthetic"
	end,
	model = "demo",
	models_by_filetype = {
		markdown = "writer",
		python = { provider = "openai", model = "cloud" },
		rust = { provider = "ollama", model = "local" },
		nix = {
			provider = "custom",
			model = "other",
			endpoint = vim.env.MOCK .. "/other",
			api_key = function(provider)
				return provider .. "-key"
			end,
		},
	},
	debounce_ms = 30,
	mappings = { accept = "<F6>", word = "<F7>", line = "<F8>" },
}
ap.setup(config)
ap.setup(config)
local function marks()
	return api.nvim_buf_get_extmarks(0, api.nvim_get_namespaces().autopilot, 0, -1, { details = true })
end
local function keys(k)
	api.nvim_feedkeys(api.nvim_replace_termcodes(k, true, false, true), "t", false)
end
local function later(ms, fn)
	vim.defer_fn(function()
		local ok, err = pcall(fn)
		if not ok then
			print(err)
			vim.cmd("cquit")
		end
	end, ms)
end
-- Inspect synthetic requests before they reach the engine. Never contact a cloud provider.
local functions = vim.fn
local send = functions.chansend
local requests = {}
vim.fn.setenv("OPENAI_API_KEY", "openai-key")
rawset(functions, "chansend", function(_, data)
	local payload = vim.json.decode(data)
	if not payload.cancel then
		table.insert(requests, payload)
	end
end)
local function test_editor()
	rawset(functions, "chansend", send)
	assert(#requests == 3, vim.inspect(requests))
	local cloud, local_model, custom = unpack(requests)
	assert(cloud.provider == "openai" and cloud.model == "cloud" and cloud.key == "openai-key" and not cloud.endpoint)
	assert(
		local_model.provider == "ollama"
			and local_model.model == "local"
			and not local_model.key
			and not local_model.endpoint
	)
	assert(custom.provider == "custom" and custom.key == "custom-key" and custom.endpoint == vim.env.MOCK .. "/other")
	assert(#marks() == 0)
	api.nvim_set_option_value("filetype", "markdown", { buf = 0 })
	keys("<C-u>slow")
	later(180, function()
		api.nvim_set_option_value("filetype", "lua", { buf = 0 })
		keys("<C-u>fast")
		later(600, function()
			local m = marks()
			assert(#m == 1 and m[1][4].virt_lines[1][1][1] == "third", vim.inspect(m))
			keys("<F7>")
			later(50, function()
				assert(api.nvim_get_current_line() == "fast first", api.nvim_get_current_line())
				keys("<F8>")
				later(50, function()
					assert(api.nvim_buf_get_lines(0, 0, 1, false)[1] == "fast first second")
					keys("<F6>")
					later(50, function()
						assert(api.nvim_get_current_line() == "third")
						assert(#marks() == 0)
						ap.stop()
						assert(vim.fn.maparg("<F6>", "i") == "")
						vim.cmd("qa!")
					end)
				end)
			end)
		end)
	end)
end

local function switch_filetype(i)
	local ft = ({ "python", "rust", "nix", "gitcommit" })[i]
	if not ft then
		test_editor()
		return
	end
	api.nvim_set_option_value("filetype", ft, { buf = 0 })
	if i == 1 then
		keys("iexcluded")
	end
	later(120, function()
		switch_filetype(i + 1)
	end)
end
switch_filetype(1)
