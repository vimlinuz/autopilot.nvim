local names = {
	c = "C",
	cpp = "C++",
	cs = "C#",
	javascript = "JavaScript",
	typescript = "TypeScript",
	javascriptreact = "JavaScript React",
	typescriptreact = "TypeScript React",
	sh = "Shell",
}

local markers = {}
for marker, types in pairs({
	["//"] = "rust c cpp cs go java javascript javascriptreact typescript typescriptreact swift kotlin zig dart php",
	["#"] = "python ruby sh bash zsh yaml toml",
	["--"] = "lua sql haskell",
}) do
	for ft in types:gmatch("%S+") do
		markers[ft] = marker
	end
end

return function(buf, config)
	if not (config.language_hint or config.indentation_hint) then
		return
	end
	local bo = vim.bo[buf]
	local ft = bo.filetype
	local marker = markers[ft] or bo.commentstring:match("^%s*(%S-)%s*%%s%s*$")
	if ft == "" or not marker or marker == "" then
		return
	end
	local lines = {}
	if config.language_hint then
		local language = names[ft] or ft:gsub("^%l", string.upper)
		table.insert(lines, marker .. " Language: " .. language)
	end
	if config.indentation_hint then
		local indent = "tabs"
		if bo.expandtab then
			local width = bo.shiftwidth == 0 and bo.tabstop or bo.shiftwidth
			indent = width .. (width == 1 and " space" or " spaces")
		end
		table.insert(lines, marker .. " Indentation: " .. indent)
	end
	return table.concat(lines, "\n") .. "\n\n"
end
