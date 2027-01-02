# Keymaps

| Insert mode | Mapping   | Action                                  |
| ----------- | --------- | --------------------------------------- |
| Alt-a       | `accept`  | Accept the remaining suggestion         |
| Alt-w       | `word`    | Accept through the next word            |
| Alt-l       | `line`    | Accept through the next newline         |
| Alt-e       | `dismiss` | Dismiss the suggestion                  |
| Alt-]       | `next`    | Next suggestion when cycling is enabled |
| Alt-[       | `prev`    | Previous cached suggestion              |
| Esc         | —         | Leave Insert mode and clear the preview |

Existing mappings visible during setup take precedence.

## Resolve a shortcut conflict

Run `:verbose imap <M-a>` in the affected buffer. If another plugin owns the shortcut, check a replacement with `:verbose imap <C-y>` before assigning it. Add this field to your existing lazy.nvim `opts` or `setup()` table.

```lua
mappings = {
  accept = "<C-y>",
  word = false,
},
```

Restart Neovim and check `:verbose imap <C-y>` again. With this setup, **Ctrl-y** accepts the remaining suggestion and Autopilot leaves **Alt-w** free. The line and dismiss shortcuts keep their defaults.

If **Alt-]** has no effect, first [enable multiple suggestions](multiple-suggestions.md). Cycling requires more than one candidate.
