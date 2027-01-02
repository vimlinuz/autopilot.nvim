# Sensitive files

Autopilot checks the buffer path before collecting completion text. By default, `allow_sensitive_files = false` blocks these names and globs for every provider, including Ollama.

```text
.env  .env.*  *.pem  *.key  *.p12  *.pfx  id_rsa  id_ed25519
credentials.json  secrets.json  secrets.yaml  secrets.yml
.netrc  .npmrc  .git-credentials  *.tfvars
```

Filetype exclusions take precedence. In particular, allowing a filename alone does not enable the `dotenv` filetype. See [how to enable dotenv with Ollama](privacy.md#use-ollama-for-all-sensitive-files).

### Allow one sensitive file with a local model

This example uses OpenAI for ordinary files. Only the project's `config/credentials.json` gets a local exception. Other files named `credentials.json` stay blocked.

```lua
require("autopilot").setup({
  provider = "openai",
  model = "gpt-4.1-mini",
  extra_sensitive_patterns = { "private/**", "*.secret" },
  allow_sensitive_files = {
    { path = "config/credentials.json", ollama_model = "qwen2.5-coder:7b" },
  },
})
```

### Use Ollama for all sensitive files

Set `allow_sensitive_files.ollama_model` to send every eligible sensitive buffer to local Ollama, including matches from `extra_sensitive_patterns`. This opts in even for private keys and production credentials. For narrower access, use the [single-file option](privacy.md#allow-one-sensitive-file-with-a-local-model).

```lua
require("autopilot").setup({
  provider = "openai",
  model = "gpt-4.1-mini",
  exclude = { "gitcommit", "gitrebase" }, -- allow the dotenv filetype
  models_by_filetype = {
    dotenv = { provider = "ollama", model = "qwen2.5-coder:7b" },
  },
  extra_sensitive_patterns = { "private/**" },
  allow_sensitive_files = {
    ollama_model = "qwen2.5-coder:7b",
    overrides = {
      [".env"] = "qwen2.5-coder:3b",
      ["credentials.json"] = "qwen2.5-coder:1.5b",
    },
  },
})
```

Here, `.env.production` uses 7B while `.env` uses 3B. Optional overrides match sensitive files only, in order of absolute path, project-relative path, then filename. Ordinary files keep their usual provider. If Ollama fails, Autopilot never retries with a cloud provider.

Filetype exclusions still win. The example removes the default `dotenv` exclusion and routes that filetype to Ollama even when the filename does not match a blocking pattern. Local completion shares text with the Ollama process. Use a trusted local server and locally installed models.

### Matching rules and exceptions

- An `ollama_model` entry overrides filetype and default providers. If Ollama fails, there is no cloud fallback.
- A string exception such as `allow_sensitive_files = { ".env.example" }` uses normal provider selection, **which can send text to the cloud**. A local model entry takes priority over a matching string.
- Exceptions are exact and case-sensitive. A bare filename matches in every directory. Paths containing `/` are relative to the nearest Git root, or Neovim's working directory outside Git. Use an absolute path to limit an exception to one checkout. Wildcards only work in blocking patterns.
- Blocking patterns ignore case. A relative pattern such as `private/**` matches at any directory depth. A symlink to a blocked target stays blocked even with a list exception.
- `allow_sensitive_files = true` turns off all filename checks. Filetype exclusions and `vim.b.autopilot_disable` still take precedence, including the default `dotenv` exclusion.

These rules check paths only. They cannot identify secrets in unnamed buffers or ordinary source files.

## Privacy and limits

- Entering Insert mode, moving or typing can send unsaved text around the cursor to the selected provider. This may include secrets and incur charges. Review the provider's retention policy. Set `vim.b.autopilot_disable = true` before entering sensitive buffers. Filetype exclusions depend on correct detection. Special, read-only and unmodifiable buffers are skipped.
- The [context window](context.md#context-window) limits the current buffer text sent per request. Paths and other buffers are omitted. Keys, URLs and prompts travel via stdin. Avoid credentials in URLs. The engine ignores curl configuration files, does not follow redirects and reports generic errors without response bodies.
- Requests time out after 20 seconds. Cancellation stops local work and stale replies are discarded. A server may continue processing a request already received.
- Text only, with one suggestion up to 16 KiB. Chat models can repeat context or return Markdown. Review suggestions before accepting. Multiline previews use virtual lines and may differ from the final layout mid-line.
