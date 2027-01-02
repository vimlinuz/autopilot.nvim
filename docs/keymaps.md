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

To change a shortcut or disable one, add `mappings = { accept = "<C-y>", word = false }` inside your existing `setup()` table. Existing mappings visible during setup take precedence.
