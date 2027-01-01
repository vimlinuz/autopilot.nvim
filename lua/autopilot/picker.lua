local api = vim.api
local M = {}

function M.float(title, items, choose)
	local buf = api.nvim_create_buf(false, true)
	api.nvim_set_option_value("bufhidden", "wipe", { buf = buf })
	local lines = {}
	local width = 48
	for i, item in ipairs(items) do
		lines[i] = "  " .. item:gsub("[%c]", " ")
		width = math.max(width, vim.fn.strdisplaywidth(lines[i]) + 2)
	end
	api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	api.nvim_set_option_value("modifiable", false, { buf = buf })
	width = math.max(1, math.min(width, vim.o.columns - 4))
	local height = math.max(1, math.min(#items, vim.o.lines - 5))
	local win = api.nvim_open_win(buf, true, {
		relative = "editor",
		style = "minimal",
		border = "rounded",
		title = " " .. title .. " ",
		title_pos = "center",
		footer = choose and " / search   Enter select   q close " or " q close ",
		width = width,
		height = height,
		row = math.floor((vim.o.lines - height) / 2) - 1,
		col = math.floor((vim.o.columns - width) / 2) - 1,
	})
	api.nvim_set_option_value("cursorline", choose ~= nil, { win = win })
	api.nvim_set_option_value("wrap", false, { win = win })
	local function close()
		api.nvim_win_close(win, true)
	end
	for _, key in ipairs({ "q", "<Esc>" }) do
		vim.keymap.set("n", key, close, { buffer = buf })
	end
	if choose then
		vim.keymap.set("n", "<CR>", function()
			local item = items[api.nvim_win_get_cursor(win)[1]]
			close()
			choose(item)
		end, { buffer = buf })
	end
end

function M.select(title, items, choose)
	local ok, pickers = pcall(require, "telescope.pickers")
	if not ok then
		return M.float(title, items, choose)
	end
	local actions = require("telescope.actions")
	local opts = require("telescope.themes").get_dropdown({ previewer = false })
	pickers
		.new(opts, {
			prompt_title = title,
			finder = require("telescope.finders").new_table({ results = items }),
			sorter = require("telescope.config").values.generic_sorter(opts),
			attach_mappings = function(prompt)
				actions.select_default:replace(function()
					local entry = require("telescope.actions.state").get_selected_entry()
					actions.close(prompt)
					if entry then
						vim.schedule(function()
							choose(entry.value)
						end)
					end
				end)
				return true
			end,
		})
		:find()
end
return M
