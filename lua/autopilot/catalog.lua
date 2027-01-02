local urls = {
	ollama = "http://127.0.0.1:11434/api/tags",
	openai = "https://api.openai.com/v1/models",
	groq = "https://api.groq.com/openai/v1/models",
	mistral = "https://api.mistral.ai/v1/models",
	deepseek = "https://api.deepseek.com/models",
	openrouter = "https://openrouter.ai/api/v1/models",
	opencode = "https://opencode.ai/inference/v1/models",
	["opencode-go"] = "https://opencode.ai/inference/go/v1/models",
	anthropic = "https://api.anthropic.com/v1/models",
	gemini = "https://generativelanguage.googleapis.com/v1beta/models",
}

local function model_name(provider, item)
	if type(item) ~= "table" then
		return
	end
	if provider == "ollama" then
		if type(item.name) == "string" and not item.name:lower():find("cloud", 1, true) then
			return item.name
		end
	elseif provider == "opencode" or provider == "opencode-go" then
		if type(item.id) ~= "string" or (item.type and item.type ~= "chat") then
			return
		end
		if item.id == "big-pickle" or item.id:match("%-free$") then
			return
		end
		return item.id
	elseif provider == "gemini" then
		if
			type(item.name) == "string"
			and type(item.supportedGenerationMethods) == "table"
			and vim.tbl_contains(item.supportedGenerationMethods, "generateContent")
		then
			return item.name:match("^models/(.+)$")
		end
	else
		return item.id
	end
end

return function(route, get_key, done, unchanged)
	local provider = route.provider
	if provider == "custom" then
		done({ route.model })
		return
	end
	local function fail(reason)
		done({}, provider .. " " .. reason)
	end
	if provider == "opencode-local" then
		local ok = pcall(
			vim.system,
			{ "opencode", "--standalone", "models" },
			{
				timeout = 10000,
				clear_env = true,
				env = require("autopilot.engine").environment(true),
				cwd = vim.fn.stdpath("data"),
			},
			vim.schedule_wrap(function(result)
				if not unchanged() then
					return
				end
				local list = {}
				for line in (result.stdout or ""):gmatch("[^\r\n]+") do
					if line:match("^[%w_.-]+/[^%c%s]+$") then
						table.insert(list, line)
					end
				end
				if result.code ~= 0 or #list == 0 then
					return fail("model lookup failed")
				end
				table.sort(list)
				done(list)
			end)
		)
		if not ok then
			fail("could not start opencode")
		end
		return
	end
	local args = { "curl", "-q", "--noproxy", "*", "-gfsS", "--max-time", "10" }
	local opts = { clear_env = true, env = { PATH = vim.env.PATH, SSL_CERT_FILE = vim.env.SSL_CERT_FILE } }
	if provider ~= "ollama" then
		local key = get_key(route)
		if type(key) ~= "string" or not key:match("^[!-~]+$") then
			return fail("API key missing or invalid")
		end
		local header = "Authorization: Bearer "
		if provider == "anthropic" then
			header = "anthropic-version: 2023-06-01\nx-api-key: "
		elseif provider == "gemini" then
			header = "x-goog-api-key: "
		end
		opts.stdin = header .. key .. "\n"
		vim.list_extend(args, { "-H", "@-" })
	end
	local names, pages = {}, {}
	local function page(query)
		if not unchanged() then
			return
		end
		if pages[query] then
			return fail("repeated page")
		end
		pages[query] = true
		local command = vim.list_extend(vim.deepcopy(args), { urls[provider] .. query })
		local started = pcall(
			vim.system,
			command,
			opts,
			vim.schedule_wrap(function(result)
				if not unchanged() then
					return
				end
				local ok, data = pcall(vim.json.decode, result.stdout or "")
				local items = ok and type(data) == "table" and (data.models or data.data)
				if result.code ~= 0 or type(items) ~= "table" then
					return fail("model lookup failed")
				end
				for _, item in ipairs(items) do
					local name = model_name(provider, item)
					if type(name) == "string" and name:match("^[^%c%s]+$") then
						names[name] = true
					end
				end
				if provider == "anthropic" and data.has_more and type(data.last_id) == "string" then
					return page("?after_id=" .. vim.uri_encode(data.last_id))
				elseif provider == "gemini" and type(data.nextPageToken) == "string" and data.nextPageToken ~= "" then
					return page("?pageToken=" .. vim.uri_encode(data.nextPageToken))
				end
				local list = vim.tbl_keys(names)
				table.sort(list)
				if #list == 0 then
					return fail("returned no models")
				end
				done(list)
			end)
		)
		if not started then
			fail("could not start curl")
		end
	end
	page("")
end
