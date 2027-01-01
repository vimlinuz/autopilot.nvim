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
	models_by_filetype = { markdown = "writer" },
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
api.nvim_set_option_value("filetype", "gitcommit", { buf = 0 })
keys("iexcluded")
later(120, function()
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
end)
