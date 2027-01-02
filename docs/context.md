# Context window

By default, Autopilot sends up to **4,096 characters** from the current buffer in both chat and FIM modes. It reserves 3,072 before the cursor and 1,024 after it. If one side is shorter, the other gets the unused space. At the end of a file, all 4,096 characters can come from before the cursor.

```lua
require("autopilot").setup({
  provider = "ollama",
  model = "qwen2.5-coder:7b",
  context_window = 4096, -- default
  context_ratio = 0.75,  -- default share before the cursor
  models_by_filetype = {
    markdown = {
      provider = "ollama",
      model = "hence-mini",
      context_window = 8192,
    },
  },
})
```

Each filetype inherits any omitted context settings. Set `context_window` to a positive integer and `context_ratio` to a number from 0 to 1. A ratio of `0.5` splits the budget evenly. Smaller windows can reduce prompt processing time. Larger windows may include more distant definitions or private text.

The budget counts Unicode code points, including newlines. It excludes chat instructions and does not change the model's token limit. Autopilot keeps the text closest to the cursor, even on very long lines.
