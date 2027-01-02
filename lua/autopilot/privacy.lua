local sensitive_patterns = {
	".env",
	".env.*",
	"*.pem",
	"*.key",
	"*.p12",
	"*.pfx",
	"id_rsa",
	"id_ed25519",
	"credentials.json",
	"secrets.json",
	"secrets.yaml",
	"secrets.yml",
	".netrc",
	".npmrc",
	".git-credentials",
	"*.tfvars",
}

return function(opts)
	opts.sensitive_globs = {}
	for _, glob in ipairs(vim.list_extend(vim.deepcopy(sensitive_patterns), opts.extra_sensitive_patterns)) do
		local pattern = (glob:find("/", 1, true) and glob:sub(1, 1) ~= "/") and "**/" .. glob or glob
		table.insert(opts.sensitive_globs, vim.regex([[\c]] .. vim.fn.glob2regpat(pattern)))
	end
	local function sensitive(path)
		local name = vim.fs.basename(path)
		for _, pattern in ipairs(opts.sensitive_globs) do
			if pattern:match_str(name) or pattern:match_str(path) then
				return true
			end
		end
		return false
	end

	local function file_policy(path)
		if path == "" or opts.allow_sensitive_files == true then
			return true
		end
		local target = vim.uv.fs_realpath(path)
		local sensitive_target = target and target ~= path and sensitive(target)
		local policy = opts.allow_sensitive_files
		if policy and policy.ollama_model then
			if not sensitive_target and not sensitive(path) then
				return true
			end
			local overrides = policy.overrides or {}
			local root = vim.fs.root(path, ".git") or vim.fn.getcwd()
			local relative = path:sub(1, #root + 1) == root .. "/" and path:sub(#root + 2)
			local model = overrides[path]
				or overrides[relative]
				or overrides[vim.fs.basename(path)]
				or policy.ollama_model
			return true, { provider = "ollama", model = model, options = policy.options }
		end
		if sensitive_target then
			return false
		end
		local allowed = not sensitive(path)
		if not opts.allow_sensitive_files then
			return allowed
		end
		local root = vim.fs.root(path, ".git") or vim.fn.getcwd()
		local name = vim.fs.basename(path)
		for _, entry in ipairs(opts.allow_sensitive_files or {}) do
			local exact = type(entry) == "string" and entry or entry.path
			if exact == name or exact == path or (exact:find("/", 1, true) and root .. "/" .. exact == path) then
				if type(entry) == "table" then
					return true, { provider = "ollama", model = entry.ollama_model, options = entry.options }
				end
				allowed = true
			end
		end
		return allowed
	end

	return file_policy, sensitive
end
