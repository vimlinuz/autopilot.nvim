local open = { [")"] = "(", ["]"] = "[", ["}"] = "{" }

-- A chat completion can finish an auto-pair on its first line, then add
-- a body. Reuse the existing closer only if it is the entire line suffix.
return function(line, col, first)
	local close = line:sub(col + 1, col + 1)
	local opener = open[close]
	if not opener or first:sub(-1) ~= close or not line:sub(col + 2):match("^%s*$") then
		return 0
	end
	-- Look for an unmatched opener, keeping work bounded on long lines.
	local pending = 0
	for i = col, math.max(1, col - 4095), -1 do
		local c = line:sub(i, i)
		if c == close then
			pending = pending + 1
		elseif c == opener then
			pending = pending - 1
			if pending < 0 then
				break
			end
		end
	end
	if pending >= 0 then
		return 0
	end
	-- A balanced call like inner() inside outer(|) still needs the outer
	-- parenthesis. Only the final byte may close a pair from the prefix.
	local depth = 0
	for i = 1, #first - 1 do
		local c = first:sub(i, i)
		if c == opener then
			depth = depth + 1
		elseif c == close then
			depth = depth - 1
			if depth < 0 then
				return 0
			end
		end
	end
	return depth == 0 and 1 or 0
end
