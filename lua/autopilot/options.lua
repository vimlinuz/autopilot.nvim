local limits = {
	ollama = "num_predict",
	openai = "max_completion_tokens",
	groq = "max_completion_tokens",
	anthropic = "max_tokens",
	mistral = "max_tokens",
	deepseek = "max_tokens",
	openrouter = "max_tokens",
	opencode = "max_tokens",
	["opencode-go"] = "max_tokens",
	custom = "max_tokens",
	gemini = "max_output_tokens",
}
local top_k = { ollama = true, anthropic = true, gemini = true, openrouter = true }

return function(provider, options, defaults)
	if options == nil then
		return defaults
	end
	assert(type(options) == "table", "Expected a table of generation options")
	assert(provider ~= "opencode-local" or not next(options), "OpenCode local manages generation options")
	local result = vim.tbl_extend("force", defaults or {}, options)
	for key, value in pairs(result) do
		local message = "Invalid options." .. tostring(key) .. " for " .. provider
		if key == "temperature" or key == "top_p" then
			local max = (key == "top_p" or provider == "anthropic") and 1 or 2
			assert(type(value) == "number" and value >= 0 and value <= max, message .. ": expected 0 to " .. max)
		elseif key == limits[provider] or (key == "top_k" and top_k[provider]) then
			assert(type(value) == "number" and value > 0 and value % 1 == 0, message .. ": expected a positive integer")
		elseif key == "stop" then
			assert(type(value) == "table" and vim.islist(value) and #value > 0, message .. ": expected a nonempty list")
			for _, sequence in ipairs(value) do
				assert(type(sequence) == "string" and sequence ~= "", message .. ": expected nonempty strings")
			end
		else
			error("Unsupported options." .. tostring(key) .. " for " .. provider)
		end
	end
	if next(result) then
		return result
	end
end
