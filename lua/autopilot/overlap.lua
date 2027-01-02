-- A shared ending may belong to an inner expression. Use the buffer's
-- matchpairs only to disambiguate, never to generate replacement text.
local function ambiguous(line, col, text, start)
	for open, close in vim.bo.matchpairs:gmatch("(.):(.)") do
		if text:sub(start, start) == close then
			local depth = 0
			for i = 1, start - 1 do
				local c = text:sub(i, i)
				if c == open then
					depth = depth + 1
				elseif c == close then
					depth = math.max(0, depth - 1)
				end
			end
			if depth > 0 then
				return true
			end
			for i = col, math.max(1, col - 4095), -1 do
				local c = line:sub(i, i)
				if c == close then
					depth = depth + 1
				elseif c == open then
					if depth == 0 then
						return false
					end
					depth = depth - 1
				end
			end
			return true
		end
	end
	return false
end

-- Return byte lengths for the edit and the part already visible inline.
return function(line, col, text)
	local suffix = line:sub(col + 1):gsub("%s+$", "")
	if suffix == "" then
		return 0, 0
	end
	local first = text:match("^[^\n]*")
	local function match(candidate)
		-- Bound work during streamed previews. Only compare exact byte ranges.
		for n = math.min(#candidate, #suffix, 4096), 1, -1 do
			local start = #candidate - n + 1
			if candidate:byte(start) == suffix:byte() and candidate:sub(start) == suffix:sub(1, n) then
				if n < #suffix and (n < 3 or suffix:sub(n, n):match("%w") and suffix:sub(n + 1, n + 1):match("%w")) then
					return 0
				end
				if suffix:sub(1, n):find("%S") and not ambiguous(line, col, candidate, start) then
					return n
				end
				return 0
			end
		end
		return 0
	end
	local head = match(first)
	local tail = #first < #text and match(text) or 0
	if tail > head then
		return tail, 0
	end
	return head, head
end
