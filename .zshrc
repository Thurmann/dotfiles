# Path to your oh-my-zsh installation.
export ZSH="$HOME/.oh-my-zsh"

ZSH_THEME="robbyrussell"

COMPLETION_WAITING_DOTS="true"

plugins=(
    git
    docker
    docker-compose
    zsh-syntax-highlighting
    zsh-autosuggestions
    ssh-agent
)

# oh-my-zsh runs compinit itself; only fall back to it when oh-my-zsh is missing
if [ -f "$ZSH/oh-my-zsh.sh" ]; then
  source "$ZSH/oh-my-zsh.sh"
else
  autoload -Uz compinit && compinit
fi

export LANG=en_US.UTF-8

if [ -f "$HOME/.functions" ]; then
  . "$HOME/.functions"
fi

if [ -f "$HOME/.aliases" ]; then
  . "$HOME/.aliases"
fi

if [ -n "$HOMEBREW_PREFIX" ] && [ -f "$HOMEBREW_PREFIX/etc/profile.d/z.sh" ]; then
  . "$HOMEBREW_PREFIX/etc/profile.d/z.sh"
fi

if command -v kubectl >/dev/null 2>&1; then
  source <(kubectl completion zsh)
fi

command -v thefuck >/dev/null 2>&1 && eval "$(thefuck --alias)"
command -v starship >/dev/null 2>&1 && eval "$(starship init zsh)"
command -v fzf >/dev/null 2>&1 && eval "$(fzf --zsh)"

export PATH="$HOME/.local/bin:$PATH"
command -v mise >/dev/null 2>&1 && eval "$(mise activate zsh)"

unset PAGER
unset LESS

if [ -n "$HOMEBREW_PREFIX" ] && [ -x "$HOMEBREW_PREFIX/opt/python@3.12/libexec/bin/python3" ]; then
  export CLOUDSDK_PYTHON="$HOMEBREW_PREFIX/opt/python@3.12/libexec/bin/python3"
fi

# Start Codex with GPT-6-Luna, medium reasoning, sandboxed with automatic approval review.
alias cdx='codex --model gpt-6-luna -c model_reasoning_effort="medium" --approve-for-me'
