# Multiple suggestions

Set `n_completions` to a positive integer. The default of `1` hides the indicator and leaves both cycling keys unbound. With a larger limit, Autopilot still generates only one suggestion until you ask for another.

## Try it with Qwen

With `qwen2.5-coder:1.5b` installed in Ollama, use this setup or merge the fields into your existing configuration.

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:1.5b",
  mode = "fim",
  n_completions = 3,
  mappings = { next = "<M-]>", prev = "<M-[>" },
  options = { stop = { "\n\n" } },
})
```

The optional blank-line stop sequence kept Qwen from continuing into another function in this run. Remove it if you want completions that span blank lines. Cycling also works with chat models and other providers.

![Qwen generates three Rust suggestions. The counter moves from 3/3 to 2/3 and back without another request, then disappears on acceptance.](demos/multiple-suggestions.gif)

Type `fn calculate_` in a Rust buffer and wait for the first completion. Press **Alt-]** twice, waiting for each response to finish. Press **Alt-[** and **Alt-]** to revisit the second and third suggestions, then **Alt-a** to accept. The demo renders actual Neovim preview updates. The key labels and request count are demo overlays.

## Reading the indicator

The counter beside the first line of ghost text shows the current position and configured limit. For example, `2/3` means you’re viewing the second suggestion and can request a third. The counter uses the `AutopilotIndicator` highlight group (linked to `NonText`) and disappears on acceptance.

## Requests and caching

Once a suggestion finishes streaming, press **Alt-]** to see the next cached suggestion or request one more. Each new request respects `throttle_ms` and may incur API charges. At the limit, **Alt-]** wraps to the first suggestion. **Alt-[** cycles backward through cached results and cancels a pending alternative.

Typing, moving the cursor, dismissing or accepting clears the alternatives. Word and line acceptance keep the remainder of the selected suggestion.

Ollama uses temperature `0.6` for additional suggestions unless you set `options.temperature`. Models can still repeat themselves. A duplicate or empty response restores the last suggestion without retrying automatically.

See also [generation options](generation.md) and [keymaps](../README.md#keymaps).
