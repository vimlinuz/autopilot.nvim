std = "luajit"
read_globals = { "vim" }

files["tests/editor.lua"] = { globals = { "vim.bo" } }
