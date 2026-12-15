#!/usr/bin/env bash

# Set up this Mac from the dotfiles checkout. Run `./bootstrap.sh --help` for the commands.
set -u

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BLUE='\033[0;36m'
NC='\033[0m'
ASSUME_YES=0
FAILED_STEPS=""

usage() {
	cat <<'EOF'
Usage: bootstrap.sh [-y|--yes] <command>

Commands:
  all        run init, tools, shell, symlink, mise, github, skills, intellij, iterm2 and macos
  init       create ~/workspace
  tools      install Homebrew and the packages in the Brewfile (macOS only)
  shell      install oh-my-zsh and its plugins, and make zsh the login shell
  symlink    link the dotfiles into $HOME and seed ~/.claude/settings.json
  mise       install the runtimes listed in ~/.config/mise/config.toml
  github     set up gh and an SSH key, then clone all your GitHub repos into ~/workspace
  skills     clone Thurmann/skills and install the agent skills
  intellij   install the IntelliJ config and plugins
  iterm2     import the iTerm2 preferences (macOS only)
  macos      apply the macOS defaults (macOS only)
  nvim       link only the LazyVim config
  jetty      set up jetty and ~/.compiled-exports (not part of all)

Options:
  -y, --yes  answer yes to every prompt; never reads stdin
EOF
}

heading() {
	printf '%b%s%b\n' "$BLUE" "$1" "$NC"
}

warn() {
	printf 'Warning: %s\n' "$1" >&2
}

is_darwin() {
	[ "$(uname -s)" = "Darwin" ]
}

# Ask a yes/no question; -y answers yes without touching stdin.
confirm() {
	local reply
	if [ "$ASSUME_YES" -eq 1 ]; then
		return 0
	fi
	read -r -p "$1 (y/n) " reply
	[ "$reply" = "y" ] || [ "$reply" = "Y" ]
}

# Put Homebrew on PATH for this run when it is installed but not yet on PATH.
# BREW_CANDIDATES (space-separated) overrides the install locations so tests can simulate a fresh Mac.
load_brew_env() {
	local brew_bin
	if command -v brew >/dev/null 2>&1; then
		return 0
	fi
	for brew_bin in ${BREW_CANDIDATES:-/opt/homebrew/bin/brew /usr/local/bin/brew}; do
		if [ -x "$brew_bin" ]; then
			eval "$("$brew_bin" shellenv)"
			return 0
		fi
	done
	return 1
}

# Link SRC at DEST. An existing real file or directory at DEST is moved to DEST.<timestamp>.bak first,
# so running this twice creates the link once and no backups.
link_file() {
	local src="$1" dest="$2" backup
	if [ ! -e "$src" ]; then
		echo "Skipping $dest: $src does not exist"
		return 0
	fi
	mkdir -p "$(dirname "$dest")"
	if [ -e "$dest" ] && [ ! -L "$dest" ]; then
		backup="$dest.$(date +'%Y%m%d%H%M%S').bak"
		mv "$dest" "$backup"
		echo "Moved existing $dest to $backup"
	fi
	ln -sfn "$src" "$dest"
	echo "Linked $dest -> $src"
}

# Read user.<key> from ~/.gitconfig, ignoring it when it is a symlink into this repo.
existing_git_value() {
	local file="$HOME/.gitconfig"
	if [ -f "$file" ] && [ ! -L "$file" ]; then
		git config --file "$file" "$1" 2>/dev/null || true
	fi
}

# Write ~/.gitconfig.local (included last by the tracked gitconfig) with the git identity.
ensure_gitconfig_local() {
	local local_file="$HOME/.gitconfig.local" name email
	if [ -e "$local_file" ]; then
		return 0
	fi
	name="${GIT_USER_NAME:-}"
	email="${GIT_USER_EMAIL:-}"
	[ -n "$name" ] || name="$(existing_git_value user.name)"
	[ -n "$email" ] || email="$(existing_git_value user.email)"
	if [ "$ASSUME_YES" -eq 0 ]; then
		[ -n "$name" ] || read -r -p "Git user name for $local_file: " name
		[ -n "$email" ] || read -r -p "Git email for $local_file: " email
	fi
	if [ -z "$name" ] || [ -z "$email" ]; then
		warn "No git identity found; create $local_file with [user] name and email"
		return 0
	fi
	printf '[user]\n\tname = %s\n\temail = %s\n' "$name" "$email" > "$local_file"
	echo "Wrote $local_file"
}

cmd_init() {
	heading "Initializing workspace"
	mkdir -p "$HOME/workspace"
}

# Keep sudo credentials fresh while the Homebrew installer runs. Its NONINTERACTIVE mode only uses
# `sudo -n`, so the password must already be cached, and the Command Line Tools install can outlast the cache.
# The loop exits by itself once the cache cannot be refreshed; stop_sudo_keepalive removes it on every path.
start_sudo_keepalive() {
	# The subshell reports its killed sleep as "Terminated: 15"; its stderr is silenced for that.
	( trap 'exit 0' TERM; while sleep 50; do sudo -n -v || exit; done ) 2>/dev/null &
	SUDO_KEEPALIVE_PID=$!
	trap 'stop_sudo_keepalive; exit 130' INT
	trap stop_sudo_keepalive EXIT
}

stop_sudo_keepalive() {
	if [ -n "${SUDO_KEEPALIVE_PID:-}" ]; then
		# Kill the sleep the loop is blocked in, or it would linger until its timer ends.
		{
			pkill -P "$SUDO_KEEPALIVE_PID" || true
			kill "$SUDO_KEEPALIVE_PID" || true
			wait "$SUDO_KEEPALIVE_PID" || true
		} 2>/dev/null
		SUDO_KEEPALIVE_PID=""
	fi
	trap - EXIT INT
}

cmd_tools() {
	if ! is_darwin; then
		echo "Skipping tools: Homebrew setup is macOS only"
		return 0
	fi
	heading "Installing Homebrew and the Brewfile packages"
	confirm "Install the Brewfile packages? This may take a while." || return 0
	local rc=0
	load_brew_env
	# -y must reach the Homebrew installer, which otherwise waits for a keypress.
	if [ "$ASSUME_YES" -eq 1 ]; then
		export NONINTERACTIVE=1
		if ! command -v brew >/dev/null 2>&1; then
			if ! sudo -v; then
				echo "tools: sudo access is required to install Homebrew" >&2
				return 1
			fi
			start_sudo_keepalive
		fi
	fi
	bash "$DOTFILES/brew-install.sh" || rc=$?
	stop_sudo_keepalive
	# Homebrew may be installed without being on PATH yet, so later steps still need it.
	load_brew_env
	return "$rc"
}

# Install oh-my-zsh only when missing; CHSH and RUNZSH are off so the installer leaves the shell alone.
install_oh_my_zsh() {
	if [ -d "$HOME/.oh-my-zsh" ]; then
		echo "oh-my-zsh already installed"
		return 0
	fi
	local installer
	installer="$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" || return 1
	RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c "$installer" "" --unattended
}

clone_if_missing() {
	if [ -d "$2" ]; then
		echo "skip $2"
		return 0
	fi
	git clone "$1" "$2"
}

install_zsh_plugins() {
	local custom="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
	clone_if_missing https://github.com/zsh-users/zsh-syntax-highlighting.git \
		"$custom/plugins/zsh-syntax-highlighting" || return 1
	clone_if_missing https://github.com/zsh-users/zsh-autosuggestions.git \
		"$custom/plugins/zsh-autosuggestions" || return 1
}

# Prefer the Homebrew zsh (newer than the system one); fall back to whichever zsh is on PATH.
zsh_path() {
	local prefix
	if prefix="$(brew --prefix 2>/dev/null)" && [ -x "$prefix/bin/zsh" ]; then
		echo "$prefix/bin/zsh"
	else
		command -v zsh
	fi
}

# $SHELL is only the shell of the environment that started bootstrap, so ask the account on macOS.
login_shell() {
	if command -v dscl >/dev/null 2>&1; then
		dscl . -read "/Users/$(id -un)" UserShell | awk '{print $2}'
	else
		echo "${SHELL:-}"
	fi
}

set_default_shell() {
	local zsh_bin
	zsh_bin="$(zsh_path)"
	if [ -z "$zsh_bin" ]; then
		warn "zsh not found; skipping the default shell change"
		return 1
	fi
	if ! grep -qxF "$zsh_bin" /etc/shells 2>/dev/null; then
		echo "$zsh_bin" | sudo tee -a /etc/shells >/dev/null || return 1
	fi
	if [ "$(login_shell)" != "$zsh_bin" ]; then
		chsh -s "$zsh_bin" || return 1
	fi
}

cmd_shell() {
	heading "Setting up zsh"
	confirm "Install oh-my-zsh, its plugins and make zsh the login shell?" || return 0
	install_oh_my_zsh || return 1
	install_zsh_plugins || return 1
	set_default_shell
}

# Link the shell, editor, terminal and git files from the repo into $HOME.
link_dotfiles() {
	local name
	for name in .aliases .bash_profile .exports .functions .vimrc .ideavimrc .zprofile .zshenv .zshrc; do
		link_file "$DOTFILES/$name" "$HOME/$name"
	done
	for name in fish/config.fish fish/alias.fish fish/export.fish starship.toml mise/config.toml \
		zed/settings.json gh/config.yml cheat/conf.yml cheat/cheatsheets/personal agents/AGENTS.md; do
		link_file "$DOTFILES/.config/$name" "$HOME/.config/$name"
	done
	link_file "$DOTFILES/nvim" "$HOME/.config/nvim"
	link_file "$DOTFILES/git/.gitconfig" "$HOME/.gitconfig"
	link_file "$DOTFILES/git/ignore" "$HOME/.config/git/ignore"
	link_file "$DOTFILES/.config/agents/AGENTS.md" "$HOME/.codex/AGENTS.md"
	link_file "$DOTFILES/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"
	mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
	link_file "$DOTFILES/ssh/config" "$HOME/.ssh/config"
}

# Claude Code's settings are copied, not linked, because Claude Code writes to them itself.
seed_claude_settings() {
	local target="$HOME/.claude/settings.json"
	if [ -e "$target" ] || [ -L "$target" ]; then
		echo "Keeping existing $target"
		return 0
	fi
	mkdir -p "$HOME/.claude"
	cp "$DOTFILES/claude/settings.json" "$target"
	echo "Seeded $target"
}

cmd_symlink() {
	heading "Linking dotfiles"
	confirm "Symlink the dotfiles into $HOME?" || return 0
	ensure_gitconfig_local
	link_dotfiles
	seed_claude_settings
}

cmd_mise() {
	heading "Installing mise runtimes"
	if ! command -v mise >/dev/null 2>&1; then
		warn "mise not found; run 'bootstrap.sh tools' first. Skipping"
		return 1
	fi
	# mise install reads the global config, so link it here: the step must work without the symlink step.
	link_file "$DOTFILES/.config/mise/config.toml" "$HOME/.config/mise/config.toml"
	(cd "$HOME" && mise install)
}

cmd_github() {
	heading "Setting up GitHub"
	confirm "Log in to gh, set up an SSH key and clone your repos?" || return 0
	bash "$DOTFILES/scripts/github.sh"
}

cmd_skills() {
	local skills_dir="$HOME/workspace/skills"
	heading "Installing agent skills from $skills_dir"
	confirm "Clone the skills repo if needed and install its skills?" || return 0
	if [ ! -d "$skills_dir/.git" ]; then
		git clone git@github.com:Thurmann/skills.git "$skills_dir" || return 1
	fi
	python3 "$skills_dir/scripts/install-skills.py"
}

cmd_intellij() {
	heading "Installing IntelliJ config"
	confirm "Copy the IntelliJ config and install its plugins? Close IntelliJ first." || return 0
	bash "$DOTFILES/scripts/intellij.sh" install
}

cmd_iterm2() {
	if ! is_darwin; then
		echo "Skipping iterm2: macOS only"
		return 0
	fi
	heading "Importing iTerm2 preferences"
	confirm "Import the iTerm2 preferences from the repo?" || return 0
	python3 "$DOTFILES/scripts/iterm2.py" import
}

cmd_macos() {
	if ! is_darwin; then
		echo "Skipping macos: macOS only"
		return 0
	fi
	heading "Applying macOS defaults"
	confirm "Apply the macOS defaults? This restarts Finder, Dock and SystemUIServer." || return 0
	bash "$DOTFILES/macos-defaults.sh"
}

cmd_nvim() {
	heading "Linking LazyVim config"
	confirm "Symlink the LazyVim config into ~/.config/nvim?" || return 0
	link_file "$DOTFILES/nvim" "$HOME/.config/nvim"
}

cmd_jetty() {
	heading "Setting up jetty"
	confirm "Set up jetty and ~/.compiled-exports?" || return 0
	bash "$DOTFILES/jetty/jetty-init.sh" || return 1
	bash "$DOTFILES/compiled-exports.sh"
}

# Run every default step in order. A failing step is reported and the rest still run.
cmd_all() {
	local step
	for step in init tools shell symlink mise github skills intellij iterm2 macos; do
		if ! "cmd_$step"; then
			warn "step '$step' failed; continuing"
			FAILED_STEPS="${FAILED_STEPS:+$FAILED_STEPS }$step"
		fi
	done
	if [ -n "$FAILED_STEPS" ]; then
		echo "Failed steps: $FAILED_STEPS"
		return 1
	fi
}

main() {
	while [ "${1:-}" = "-y" ] || [ "${1:-}" = "--yes" ]; do
		ASSUME_YES=1
		shift
	done
	case "${1:-}" in
	all) cmd_all ;;
	init | tools | shell | symlink | mise | github | skills | intellij | iterm2 | macos | nvim | jetty)
		"cmd_$1" ;;
	-h | --help) usage ;;
	*)
		usage
		return 1
		;;
	esac
}

main "$@"
