# Bash Profile

if ! command -v brew >/dev/null 2>&1 && [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
fi

if command -v brew >/dev/null 2>&1; then
    BREW_PREFIX="$(brew --prefix)"

    if [ -f "$BREW_PREFIX/etc/bash_completion" ]; then
        . "$BREW_PREFIX/etc/bash_completion"
    fi

    if [ -f "$BREW_PREFIX/opt/bash-git-prompt/share/gitprompt.sh" ]; then
        __GIT_PROMPT_DIR="$BREW_PREFIX/opt/bash-git-prompt/share"
        . "$BREW_PREFIX/opt/bash-git-prompt/share/gitprompt.sh"
    fi

    if [ -f "$BREW_PREFIX/etc/profile.d/z.sh" ]; then
        . "$BREW_PREFIX/etc/profile.d/z.sh"
    fi
fi

shopt -s expand_aliases

for f in "$HOME/.compiled-exports" "$HOME/.exports" "$HOME/.functions" "$HOME/.aliases"; do
    if [ -f "$f" ]; then
        # shellcheck source=/dev/null
        . "$f"
    fi
done

# Case-insensitive globbing (used in pathname expansion)
shopt -s nocaseglob;

# Append to the Bash history file, rather than overwriting it
shopt -s histappend;

# Autocorrect typos in path names when using `cd`
shopt -s cdspell;

# Add tab completion for SSH hostnames based on ~/.ssh/config, ignoring wildcards
[ -e "$HOME/.ssh/config" ] && complete -o "default" -o "nospace" -W "$(grep "^Host" ~/.ssh/config | grep -v "[?*]" | cut -d " " -f2- | tr ' ' '\n')" scp sftp ssh;

export PATH="$HOME/.local/bin:$PATH"

if [ -f "$HOME/.cargo/env" ]; then
    . "$HOME/.cargo/env"
fi

if command -v mise >/dev/null 2>&1; then
    eval "$(mise activate bash)"
fi
