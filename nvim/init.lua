-- Select the native Ruff server before LazyVim loads its Python extra.
vim.g.lazyvim_python_ruff = "ruff"

-- Load LazyVim. Language servers are configured in lua/plugins/lsp.lua.
require("config.lazy")
