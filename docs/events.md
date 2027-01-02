# Request and suggestion events

Autopilot emits Neovim `User` events automatically. Set `spinner = false` in your existing setup to replace the built-in spinner. Streaming and acceptance animations have their own settings.

| Pattern                        | When it fires                                                                                                |
| ------------------------------ | ------------------------------------------------------------------------------------------------------------ |
| `AutopilotRequestStarted`      | An eligible request begins after debounce, throttling and file checks, before key lookup and engine startup. |
| `AutopilotRequestFinished`     | The engine returns a final result, including an empty or duplicate result.                                   |
| `AutopilotRequestCancelled`    | Autopilot abandons a pending request, including when typing resumes.                                         |
| `AutopilotRequestFailed`       | Key lookup, engine startup, transport or generation fails.                                                   |
| `AutopilotSuggestionAccepted`  | A word, line or full suggestion has been inserted.                                                           |
| `AutopilotSuggestionDismissed` | A visible suggestion is dismissed or invalidated, including by typing or leaving Insert mode.                |

Every started request has one terminal event during normal operation. Streaming chunks fire no events. Accepting a pending stream cancels the request before reporting acceptance. Cycling through cached suggestions emits no events. Generating a new alternative starts its own request.

Callbacks run on the next main loop turn. Use `event.data.bufnr` for the originating buffer and `event.data.request_id` to correlate events, including accepts from cached suggestions. Check buffer validity before drawing. The remaining fields are `provider` and `model`. Model labels support simple names, tags and `org/model` identifiers. Other formats such as absolute paths are omitted. Use public model identifiers. Payloads exclude source text, suggestions, prompts, file names, endpoints, credentials and error messages.

## Animate the statusline

![Japanese characters cycle beside Autopilot while Qwen streams a Rust completion, then disappear when the request finishes.](demos/japanese-statusline.gif)

Recorded with Qwen2.5-Coder 1.5B on local Ollama. The GIF renders the statusline and ghost text captured from Neovim.

This example cycles through Japanese characters every 120 ms while a request runs. It stops on all three terminal events and ignores stops for older requests.

```lua
local group = vim.api.nvim_create_augroup("MyAutopilotUI", { clear = true })
local frames = { "ア", "イ", "ウ", "エ", "オ" }
local active

vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = "AutopilotRequestStarted",
  callback = function(event)
    local id = event.data.request_id
    active = id
    local i = 1
    local function tick()
      if active ~= id then return end
      vim.g.autopilot_frame = frames[i]
      vim.cmd("redrawstatus")
      i = i % #frames + 1
      vim.defer_fn(tick, 120)
    end
    tick()
  end,
})

vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = {
    "AutopilotRequestFinished",
    "AutopilotRequestCancelled",
    "AutopilotRequestFailed",
  },
  callback = function(event)
    if active ~= event.data.request_id then return end
    active = nil
    vim.g.autopilot_frame = ""
    vim.cmd("redrawstatus")
  end,
})

vim.opt.statusline:append("%{get(g:,'autopilot_frame','')}")
```

For Lualine, replace the final line with a component in your existing section, such as `function() return vim.g.autopilot_frame or "" end`. Adjust Lualine's refresh interval if frames appear to skip.

## Six-character Japanese spinner

![Six katakana characters scroll beside fn calculate_ until the Rust completion appears.](demos/japanese-spinner.gif)

This demo renders Neovim frames captured with local Qwen2.5-Coder 1.5B and `stream = false` so you can see a full rotation. With streaming enabled, the first preview can arrive before the spinner completes a cycle.

You can also animate six katakana characters together at the end of the current line. The [built-in spinner](configuration.md#spinner) handles the timing and cleanup, so this version needs no event callbacks.

Replace `spinner = false` in your existing `setup()` with the following option.

```lua
spinner = {
  waiting = {
    frames = { "・・・・・・", "・・アイ・・" },
    interval = 300,
  },
  generating = {
    frames = {
      "アイウエオカ",
      "イウエオカア",
      "ウエオカアイ",
      "エオカアイウ",
      "オカアイウエ",
      "カアイウエオ",
    },
    interval = 120,
  },
},
```

Each frame shifts the characters one place to the left and wraps the first character around to the right. All six stay visible during generation until the first preview arrives, the request ends or you cancel it. The slower waiting frames appear only when throttling delays a request.

For a smaller spinner, use `frames = { "ア", "イ", "ウ", "エ", "オ", "カ" }` under `generating` to show one character at a time.
