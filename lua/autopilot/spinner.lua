local function theme(waiting, generating)
	return {
		waiting = { frames = waiting, interval = 300 },
		generating = { frames = generating, interval = 100 },
	}
end

local themes = {
	dots = theme({ " · ", "· ·" }, { "●··", "•●·", "·•●", "··●", "·●•", "●•·" }),
	braille = theme(
		{ "⠁", "⠂", "⠄", "⠂" },
		{ "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
	),
	pulse = theme({ "·", "∘" }, { "○", "◉", "●", "◉" }),
	orbit = theme({ "───", "─·─" }, { "●──", "─●─", "──●", "─●─" }),
}

return function(value)
	if value == false then
		return false
	end
	if value == true then
		return themes.dots
	end
	if type(value) == "string" then
		return assert(themes[value], "Unknown spinner theme: " .. value)
	end
	assert(type(value) == "table", "Expected a boolean, theme name or custom spinner")
	for _, name in ipairs({ "waiting", "generating" }) do
		local phase = value[name]
		local label = "spinner." .. name
		assert(type(phase) == "table", "Missing " .. label)
		local frames, interval = phase.frames, phase.interval
		assert(
			type(frames) == "table" and vim.islist(frames) and #frames > 0,
			label .. ".frames must be a nonempty list"
		)
		for _, frame in ipairs(frames) do
			assert(
				type(frame) == "string" and frame ~= "" and not frame:find("%c"),
				label .. " requires single-line frames"
			)
		end
		assert(
			type(interval) == "number" and interval > 0 and interval % 1 == 0,
			label .. ".interval must be a positive integer"
		)
	end
	return value
end
