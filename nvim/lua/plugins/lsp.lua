return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        ruff = {
          cmd = { "ruff", "server" },
        },
        kotlin_language_server = {},
      },
    },
  },
}
