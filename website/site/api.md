# Lua API

Load the module with `local pilot = require("autopilot")`. Call these functions with a dot.

## Setup and shutdown

- `pilot.setup(config)` stops the previous instance and applies a fresh [configuration](./configuration.md). Pass the complete settings each time.
- `pilot.stop()` stops Autopilot across buffers. Run setup again to restart.
- Set `vim.b.autopilot_disable = true` to skip just the current buffer. Set it to `false` to resume.

## Suggestion controls

| Function               | Effect                                                                |
| ---------------------- | --------------------------------------------------------------------- |
| `pilot.accept()`       | Insert the remaining suggestion.                                      |
| `pilot.accept("word")` | Insert leading whitespace and the next group of non-space characters. |
| `pilot.accept("line")` | Insert through the next newline or the rest of the suggestion.        |
| `pilot.dismiss()`      | Clear the preview.                                                    |
| `pilot.next()`         | Advance to the next alternative when cycling is enabled.              |
| `pilot.prev()`         | Return to a cached alternative.                                       |

For example, add a buffer-local shortcut after setup in a Lua filetype script such as `after/ftplugin/lua.lua`.

```lua
local pilot = require("autopilot")
vim.keymap.set("i", "<C-g>w", function()
  pilot.accept("word")
end, { buffer = true, desc = "Accept one Autopilot word" })
```

For a statusline integration, subscribe to [request and suggestion events](./events.md).
