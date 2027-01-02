local api = vim.api

-- Common named nodes across Lua, Python, JS/TS, Rust, Go and C-family grammars.
local kinds = {}
for category, names in pairs({
	imports = "import_statement import_from_statement import_declaration use_declaration preproc_include",
	signatures = [[function_declaration function_definition function_item method_definition method_declaration
		class_declaration class_definition struct_item impl_item trait_item mod_item interface_declaration]],
	declarations = [[variable_declaration lexical_declaration declaration assignment assignment_statement
		let_declaration const_item var_declaration short_var_declaration field_declaration]],
}) do
	for name in names:gmatch("%S+") do
		kinds[name] = category
	end
end

local function collect(buf, root, row, col, settings, budget)
	local groups = { enclosing_scope = {}, imports = {}, declarations = {}, signatures = {} }
	local node = root:named_descendant_for_range(row, col, row, col)
	local scope
	while node do
		local start = node:start()
		if kinds[node:type()] == "signatures" and settings.enclosing_scope then
			scope = scope or start
			table.insert(groups.enclosing_scope, start)
		end
		-- Inspect siblings along the cursor path, skipping unrelated function bodies.
		-- Bound work on large lists while still checking file headers for imports.
		local count = node:named_child_count()
		local function visit(i)
			local child = node:named_child(i)
			local line = child:start()
			local category = kinds[child:type()]
			if
				line < row
				and child:type() == "variable_declaration"
				and api.nvim_buf_get_offset(buf, line + 1) - api.nvim_buf_get_offset(buf, line) <= budget * 4
			then
				local head = api.nvim_buf_get_lines(buf, line, line + 1, false)[1]
				if head:match("=%s*require%f[%W]") then
					category = "imports"
				end
			end
			if line >= row or not category or not settings[category] then
				return
			end
			local last, finish = child:end_()
			if last < row or (last == row and finish == 0) then
				table.insert(groups[category], line)
			end
		end
		local lo, hi = 0, count
		while lo < hi do
			local mid = math.floor((lo + hi) / 2)
			if node:named_child(mid):start() < row then
				lo = mid + 1
			else
				hi = mid
			end
		end
		for i = lo - 1, math.max(0, lo - 96), -1 do
			visit(i)
		end
		for i = 0, math.min(31, lo - 97) do
			visit(i)
		end
		node = node:parent()
	end
	return groups, scope
end

return function(buf, row, col, before, budget, strategy, settings)
	if strategy == "hybrid" and api.nvim_buf_get_offset(buf, row) + col == #before then
		return
	end
	local parser = vim.treesitter.get_parser(buf, nil, { error = false })
	if not parser then
		return
	end
	local trees = parser:parse({ row, row + 1 })
	if not trees or not trees[1] then
		return
	end
	local groups, scope = collect(buf, trees[1]:root(), row, col, settings, budget)
	local lines = vim.split(before, "\n", { plain = true })
	local first = row - #lines + 1
	-- Take whole lines within the current scope. Hybrid can also keep
	-- the tail of a long line and extend beyond the enclosing function.
	local function nearby(limit, cutoff)
		local index = #lines
		local spare = limit - vim.fn.strchars(lines[index])
		while index > 1 and first + index - 2 >= cutoff do
			local tail = lines[index - 1] .. "\n"
			local cost = vim.fn.strchars(tail)
			if cost > spare then
				if strategy == "hybrid" and spare > 0 then
					local partial = vim.fn.strcharpart(tail, cost - spare)
					return partial .. table.concat(lines, "\n", index), first + index - 2
				end
				break
			end
			spare = spare - cost
			index = index - 1
		end
		return table.concat(lines, "\n", index), first + index - 1
	end

	local reserve = math.floor(budget / (strategy == "hybrid" and 3 or 2))
	local cutoff = strategy == "treesitter" and scope or first
	local local_text, boundary = nearby(budget - reserve, cutoff)
	local remaining = budget - vim.fn.strchars(local_text)
	local selected, rows = {}, {}
	for _, category in ipairs({ "enclosing_scope", "imports", "declarations", "signatures" }) do
		for _, line in ipairs(groups[category]) do
			if line < boundary and not selected[line] then
				local bytes = api.nvim_buf_get_offset(buf, line + 1) - api.nvim_buf_get_offset(buf, line)
				if bytes <= remaining * 4 then
					local text = api.nvim_buf_get_lines(buf, line, line + 1, false)[1]
					local cost = vim.fn.strchars(text) + 1
					if cost <= remaining then
						selected[line] = text
						table.insert(rows, line)
						remaining = remaining - cost
					end
				end
			end
		end
	end
	if #rows == 0 then
		return
	end
	table.sort(rows)
	local parts = {}
	for _, line in ipairs(rows) do
		table.insert(parts, selected[line])
	end
	-- Reclaim spare space without repeating the last selected line.
	local expanded = nearby(vim.fn.strchars(local_text) + remaining, math.max(cutoff, rows[#rows] + 1))
	table.insert(parts, expanded)
	return table.concat(parts, "\n")
end
