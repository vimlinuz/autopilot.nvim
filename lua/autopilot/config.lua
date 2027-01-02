local scopes = { "buffer", "filetype", "global" }
local keys = {
	openai = "OPENAI_API_KEY",
	groq = "GROQ_API_KEY",
	mistral = "MISTRAL_API_KEY",
	deepseek = "DEEPSEEK_API_KEY",
	openrouter = "OPENROUTER_API_KEY",
	opencode = "OPENCODE_API_KEY",
	["opencode-go"] = "OPENCODE_API_KEY",
	anthropic = "ANTHROPIC_API_KEY",
	gemini = "GEMINI_API_KEY",
	custom = "AUTOPILOT_API_KEY",
}

local function get_key(route)
	local provider = route.provider
	if provider == "ollama" or provider == "opencode-local" then
		return
	end
	if route.api_key then
		local ok, key = pcall(route.api_key, provider)
		if not ok or type(key) ~= "string" then
			return nil, "key callback failed"
		end
		return key
	end
	if keys[provider] then
		return vim.env[keys[provider]]
	end
end

local fim_providers = { ollama = true, mistral = true, deepseek = true, custom = true }

local function validate_mode(provider, mode)
	assert(mode == nil or mode == "chat" or mode == "fim" or mode == "auto", "Expected mode 'chat', 'fim' or 'auto'")
	assert(
		mode ~= "fim" or fim_providers[provider],
		"FIM requires Ollama, Mistral, DeepSeek or a compatible custom endpoint"
	)
end

local categories = { imports = true, signatures = true, declarations = true, enclosing_scope = true }

local function validate_route(route)
	local strategy = route.context_strategy
	assert(
		strategy == nil or strategy == "window" or strategy == "hybrid" or strategy == "treesitter",
		"context_strategy must be 'window', 'hybrid' or 'treesitter'"
	)
	if route.treesitter ~= nil then
		assert(type(route.treesitter) == "table", "treesitter must be a table")
		for key, value in pairs(route.treesitter) do
			assert(categories[key] and type(value) == "boolean", "Invalid treesitter setting " .. tostring(key))
		end
	end
	assert(route.stream == nil or type(route.stream) == "boolean", "stream must be a boolean")
	local size, ratio = route.context_window, route.context_ratio
	assert(
		size == nil or (type(size) == "number" and size > 0 and size % 1 == 0),
		"context_window must be a positive integer"
	)
	assert(
		ratio == nil or (type(ratio) == "number" and ratio >= 0 and ratio <= 1),
		"context_ratio must be between 0 and 1"
	)
	validate_mode(route.provider, route.mode)
end

local function resolve_config(config, warn)
	local opts = vim.tbl_deep_extend("force", {
		provider = "ollama",
		binary = "autopilot-nvim",
		auto_install = true,
		auto_update = true,
		stream = true,
		completion_reuse = "conservative",
		n_completions = 1,
		completion = { inline = true, blink = false, cmp = false, lsp = false, lsp_inline = false },
		chat = { context_order = "prefix_first", include_examples = false },
		fim = { language_hint = false, indentation_hint = false },
		accept_animation = { enabled = true, duration = 160, fps = 60 },
		stream_animation = { enabled = true, duration = 80, fps = 30 },
		debounce_ms = 350,
		throttle_ms = 1000,
		provider_throttle_ms = {},
		adaptive_debounce = {
			enabled = false,
			slow_threshold_ms = 200,
			slow_ms = 150,
			newline_ms = 75,
			trigger_ms = 100,
		},
		context_strategy = "window",
		treesitter = vim.deepcopy(categories),
		context_window = 4096,
		context_ratio = 0.75,
		spinner = true,
		models_by_filetype = {},
		model_picker = { model_scope = "buffer" },
		allow_sensitive_files = false,
		extra_sensitive_patterns = {},
		exclude = { "gitcommit", "gitrebase", "dotenv" },
		mappings = {
			accept = "<M-a>",
			word = "<M-w>",
			line = "<M-l>",
			dismiss = "<M-e>",
			next = "<M-]>",
			prev = "<M-[>",
		},
	}, vim.deepcopy(config or {}))
	assert(
		type(opts.auto_install) == "boolean" and type(opts.auto_update) == "boolean",
		"Expected boolean installation options"
	)
	local interfaces = opts.completion
	assert(type(interfaces) == "table", "completion must be a table")
	for _, name in ipairs({ "inline", "blink", "cmp", "lsp", "lsp_inline" }) do
		assert(type(interfaces[name]) == "boolean", "completion." .. name .. " must be a boolean")
	end
	for name, version in pairs({ lsp = "0.11", lsp_inline = "0.12" }) do
		if interfaces[name] and vim.fn.has("nvim-" .. version) == 0 then
			interfaces[name] = false
			warn(name .. " requires Neovim " .. version .. "+")
		end
	end
	if interfaces.lsp_inline then
		interfaces.inline = false
	end
	assert(
		type(opts.n_completions) == "number" and opts.n_completions >= 1 and opts.n_completions % 1 == 0,
		"n_completions must be a positive integer"
	)
	if opts.n_completions == 1 then
		opts.mappings.next, opts.mappings.prev = nil, nil
	end
	assert(
		type(opts.chat) == "table"
			and (opts.chat.context_order == "prefix_first" or opts.chat.context_order == "suffix_first")
			and type(opts.chat.include_examples) == "boolean",
		"Expected chat.context_order 'prefix_first' or 'suffix_first' and boolean chat.include_examples"
	)
	assert(
		type(opts.fim) == "table"
			and type(opts.fim.language_hint) == "boolean"
			and type(opts.fim.indentation_hint) == "boolean",
		"Expected boolean fim.language_hint and fim.indentation_hint"
	)
	opts.spinner = require("autopilot.spinner")(opts.spinner)
	for _, name in ipairs({ "stream_animation", "accept_animation" }) do
		local animation = opts[name]
		assert(
			type(animation) == "table" and type(animation.enabled) == "boolean",
			"Expected " .. name .. ".enabled boolean"
		)
		for _, key in ipairs({ "duration", "fps" }) do
			local n = animation[key]
			assert(type(n) == "number" and n > 0 and n % 1 == 0, name .. "." .. key .. " must be a positive integer")
		end
	end
	assert(
		opts.completion_reuse == "conservative" or opts.completion_reuse == "optimistic",
		"completion_reuse must be 'conservative' or 'optimistic'"
	)
	local function milliseconds(name, value)
		assert(type(value) == "number" and value >= 0 and value % 1 == 0, name .. " must be a non-negative integer")
	end
	milliseconds("debounce_ms", opts.debounce_ms)
	milliseconds("throttle_ms", opts.throttle_ms)
	local adaptive = opts.adaptive_debounce
	assert(
		type(adaptive) == "table" and type(adaptive.enabled) == "boolean",
		"Expected adaptive_debounce.enabled boolean"
	)
	for _, name in ipairs({ "slow_threshold_ms", "slow_ms", "newline_ms", "trigger_ms" }) do
		milliseconds("adaptive_debounce." .. name, adaptive[name])
	end
	assert(type(opts.provider_throttle_ms) == "table", "Expected provider_throttle_ms table")
	for provider, interval in pairs(opts.provider_throttle_ms) do
		assert(keys[provider] or provider == "ollama" or provider == "opencode-local", "Unknown throttle provider")
		milliseconds("provider_throttle_ms." .. provider, interval)
	end
	local file_policy, sensitive = require("autopilot.privacy")(opts)
	local options = require("autopilot.options")
	opts.options = options(opts.provider, opts.options)
	local function resolve(provider, settings)
		return options(provider, settings, provider == opts.provider and opts.options or nil)
	end
	local policy = opts.allow_sensitive_files
	if type(policy) == "table" and policy.ollama_model ~= nil then
		policy.options = resolve("ollama", policy.options)
		assert(type(policy.ollama_model) == "string" and policy.ollama_model:find("%S"), "Expected an Ollama model")
		assert(policy.overrides == nil or type(policy.overrides) == "table", "Expected a table of model overrides")
		for path, model in pairs(policy.overrides or {}) do
			assert(
				type(path) == "string" and path ~= "" and type(model) == "string" and model:find("%S"),
				"Expected a filename mapped to an Ollama model"
			)
		end
	elseif type(policy) ~= "boolean" then
		assert(vim.islist(policy), "allow_sensitive_files must be a boolean, list or Ollama configuration")
		for _, entry in ipairs(opts.allow_sensitive_files) do
			if type(entry) ~= "string" then
				assert(
					type(entry) == "table"
						and type(entry.path) == "string"
						and type(entry.ollama_model) == "string"
						and entry.ollama_model:find("%S"),
					"Expected a filename or { path, ollama_model }"
				)
				entry.options = resolve("ollama", entry.options)
			end
		end
	end
	validate_route(opts)
	for ft, override in pairs(opts.models_by_filetype) do
		if type(override) ~= "string" then
			local message = "Invalid models_by_filetype entry for " .. tostring(ft)
			assert(
				type(override) == "table" and type(override.model) == "string" and override.model:find("%S"),
				message
			)
			assert(
				override.provider == "ollama" or override.provider == "opencode-local" or keys[override.provider],
				message .. ": unknown provider"
			)
			validate_route(override)
			override.treesitter = vim.tbl_extend("force", opts.treesitter, override.treesitter or {})
			override.options = resolve(override.provider, override.options)
			if override.provider == "custom" then
				assert(
					type(override.endpoint) == "string" and override.endpoint:find("%S"),
					message .. ": missing endpoint"
				)
			end
		end
	end

	assert(
		type(opts.model_picker) == "table" and vim.tbl_contains(scopes, opts.model_picker.model_scope),
		"model_picker.model_scope must be buffer, filetype or global"
	)
	return opts, file_policy, sensitive
end

return {
	fim_providers = fim_providers,
	validate_mode = validate_mode,
	resolve = resolve_config,
	get_key = get_key,
	keys = keys,
	scopes = scopes,
}
