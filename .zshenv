# Minimal: zsh reads this for every shell, so keep it free of side effects.
if [ -f "$HOME/.exports" ]; then
  . "$HOME/.exports"
fi

if [ -f "$HOME/.cargo/env" ]; then
  . "$HOME/.cargo/env"
fi
