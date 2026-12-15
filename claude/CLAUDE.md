# Shell

- The Bash tool runs zsh. zsh does not word-split unquoted `$var`: use arrays, `${=var}`, or wrap multi-word logic in `bash -c '…'`.
- Don't define one-letter shell functions; they clash with my aliases.

# Shared agent rules

@~/.config/agents/AGENTS.md
