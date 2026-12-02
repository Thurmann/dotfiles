#!/usr/bin/env bash
# Behavior of bootstrap.sh, run non-interactively (-y) inside the sandbox HOME.
. "$(dirname "$0")/lib.sh"

LINK_PAIRS=".aliases:.aliases .bash_profile:.bash_profile .exports:.exports .functions:.functions
.vimrc:.vimrc .ideavimrc:.ideavimrc .zprofile:.zprofile .zshenv:.zshenv .zshrc:.zshrc
.config/fish/config.fish:.config/fish/config.fish .config/fish/alias.fish:.config/fish/alias.fish
.config/fish/export.fish:.config/fish/export.fish .config/starship.toml:.config/starship.toml
.config/mise/config.toml:.config/mise/config.toml
.config/zed/settings.json:.config/zed/settings.json .config/gh/config.yml:.config/gh/config.yml
.config/nvim:nvim .gitconfig:git/.gitconfig .config/git/ignore:git/ignore .ssh/config:ssh/config"

# Runs bootstrap.sh -y with the given arguments; sets BOOT_RC and BOOT_OUT.
boot() {
	BOOT_OUT="$SANDBOX/boot.out"
	BOOT_RC=0
	bash "$REPO_DIR/bootstrap.sh" -y "$@" </dev/null >"$BOOT_OUT" 2>&1 || BOOT_RC=$?
}

# Replaces the default git stub: "clone" only creates the target directory.
stub_git_clone() {
	cat >"$STUB_BIN/git" <<'EOF'
#!/usr/bin/env bash
echo "git $*" >>"$CALLS_LOG"
if [ "$1" = clone ]; then
	for last in "$@"; do :; done
	mkdir -p "$last"
fi
EOF
	chmod +x "$STUB_BIN/git"
}

# Replaces the default brew stub: "brew --prefix" prints a fake prefix holding an
# executable bin/zsh. Exports FAKE_PREFIX.
stub_brew_prefix() {
	export FAKE_PREFIX="$SANDBOX/prefix"
	mkdir -p "$FAKE_PREFIX/bin"
	printf '#!/usr/bin/env bash\n' >"$FAKE_PREFIX/bin/zsh"
	chmod +x "$FAKE_PREFIX/bin/zsh"
	cat >"$STUB_BIN/brew" <<'EOF'
#!/usr/bin/env bash
echo "brew $*" >>"$CALLS_LOG"
if [ "$1" = --prefix ]; then echo "$FAKE_PREFIX"; fi
EOF
	chmod +x "$STUB_BIN/brew"
}

# Stubs dscl: the login shell it reports is $USER_SHELL, so the real dscl is never used.
stub_user_shell() {
	export USER_SHELL=/bin/bash
	stub dscl 'echo "UserShell: $USER_SHELL"'
}

test_no_command_prints_usage_with_every_command_and_exits_1() {
	local rc=0 cmd
	bash "$REPO_DIR/bootstrap.sh" </dev/null >"$SANDBOX/usage.out" 2>&1 || rc=$?
	assert_eq "$rc" 1 "exit code"
	for cmd in all init tools shell symlink mise github skills intellij iterm2 macos jetty; do
		assert_contains "$SANDBOX/usage.out" "$cmd"
	done
}

test_unknown_command_exits_1() {
	boot bogus-command
	assert_eq "$BOOT_RC" 1 "exit code"
}

test_symlink_creates_every_planned_link() {
	local pair
	boot symlink
	for pair in $LINK_PAIRS; do
		assert_link "$HOME/${pair%%:*}" "$REPO_DIR/${pair#*:}"
	done
}

# Ghostty config moved to a separate cross-platform repo, so symlink must not create it.
test_symlink_does_not_create_ghostty_config() {
	boot symlink
	assert_link "$HOME/.zshrc" "$REPO_DIR/.zshrc"
	assert_no_file "$HOME/.config/ghostty/config"
}

test_symlink_creates_ssh_dir_with_mode_700() {
	boot symlink
	assert_eq "$(stat -f %Lp "$HOME/.ssh" 2>/dev/null)" 700 "HOME/.ssh mode"
}

test_symlink_does_not_link_fish_completions() {
	boot symlink
	assert_link "$HOME/.zshrc" "$REPO_DIR/.zshrc"
	[ ! -L "$HOME/.config/fish/completions" ] || _fail "fish completions must not be linked"
}

test_symlink_backs_up_existing_regular_file() {
	echo "old zshrc" >"$HOME/.zshrc"
	boot symlink
	assert_link "$HOME/.zshrc" "$REPO_DIR/.zshrc"
	local bak
	bak="$(ls "$HOME"/.zshrc.*.bak 2>/dev/null | head -1)"
	[ -n "$bak" ] || _fail "no .zshrc.<timestamp>.bak backup created"
	assert_eq "$(cat "$bak")" "old zshrc" "backup content"
}

test_symlink_backs_up_existing_nvim_directory() {
	mkdir -p "$HOME/.config/nvim"
	echo "mine" >"$HOME/.config/nvim/init.lua"
	boot symlink
	assert_link "$HOME/.config/nvim" "$REPO_DIR/nvim"
	local bak
	bak="$(ls -d "$HOME"/.config/nvim.*.bak 2>/dev/null | head -1)"
	[ -n "$bak" ] || _fail "no ~/.config/nvim.<timestamp>.bak backup created"
	assert_eq "$(cat "$bak/init.lua")" "mine" "backed up nvim content"
}

test_symlink_twice_creates_no_extra_backups() {
	echo "old zshrc" >"$HOME/.zshrc"
	boot symlink
	local before after
	before="$(find "$HOME" -name '*.bak' | sort)"
	boot symlink
	after="$(find "$HOME" -name '*.bak' | sort)"
	assert_eq "$after" "$before" "backup files after second run"
	assert_link "$HOME/.zshrc" "$REPO_DIR/.zshrc"
	assert_link "$HOME/.config/nvim" "$REPO_DIR/nvim"
}

test_symlink_seeds_claude_settings_when_missing() {
	boot symlink
	assert_eq "$BOOT_RC" 0 "exit code"
	assert_file "$HOME/.claude/settings.json"
	[ ! -L "$HOME/.claude/settings.json" ] || _fail "claude settings must be a copy, not a link"
	cmp -s "$REPO_DIR/claude/settings.json" "$HOME/.claude/settings.json" ||
		_fail "seeded settings differ from claude/settings.json"
}

test_symlink_keeps_existing_claude_settings() {
	mkdir -p "$HOME/.claude"
	echo '{"custom": true}' >"$HOME/.claude/settings.json"
	boot symlink
	assert_link "$HOME/.zshrc" "$REPO_DIR/.zshrc"
	assert_eq "$(cat "$HOME/.claude/settings.json")" '{"custom": true}' "existing settings"
}

test_gitconfig_local_written_from_env_vars() {
	export GIT_USER_NAME="Sandbox User"
	export GIT_USER_EMAIL="sandbox@example.com"
	boot symlink
	assert_file "$HOME/.gitconfig.local"
	assert_contains "$HOME/.gitconfig.local" "name = Sandbox User"
	assert_contains "$HOME/.gitconfig.local" "email = sandbox@example.com"
}

test_gitconfig_local_copied_from_existing_gitconfig() {
	printf '[user]\n\tname = Old Name\n\temail = old@example.com\n' >"$HOME/.gitconfig"
	boot symlink
	assert_file "$HOME/.gitconfig.local"
	assert_contains "$HOME/.gitconfig.local" "Old Name"
	assert_contains "$HOME/.gitconfig.local" "old@example.com"
}

test_gitconfig_local_existing_file_is_not_modified() {
	printf '[user]\n\tname = Keep Me\n' >"$HOME/.gitconfig.local"
	export GIT_USER_NAME="Other Name"
	boot symlink
	assert_link "$HOME/.zshrc" "$REPO_DIR/.zshrc"
	assert_eq "$(cat "$HOME/.gitconfig.local")" "$(printf '[user]\n\tname = Keep Me')" "content"
}

test_gitconfig_local_skipped_without_source_under_yes() {
	boot symlink
	assert_link "$HOME/.zshrc" "$REPO_DIR/.zshrc"
	assert_no_file "$HOME/.gitconfig.local"
}

test_shell_skips_oh_my_zsh_install_when_present() {
	stub_user_shell
	stub_git_clone
	stub_brew_prefix
	mkdir -p "$HOME/.oh-my-zsh"
	export SHELL=/bin/bash
	boot shell
	assert_called "chsh -s"
	assert_not_called "curl"
}

test_shell_installs_oh_my_zsh_when_missing() {
	stub_user_shell
	stub_git_clone
	boot shell
	assert_called "raw.githubusercontent.com/ohmyzsh/ohmyzsh"
}

test_shell_skips_plugin_clone_when_present() {
	stub_user_shell
	stub_git_clone
	mkdir -p "$HOME/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting"
	mkdir -p "$HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions"
	stub_brew_prefix
	export SHELL=/bin/bash
	boot shell
	assert_called "chsh -s"
	assert_not_called "clone"
}

test_shell_clones_missing_plugins() {
	stub_user_shell
	stub_git_clone
	mkdir -p "$HOME/.oh-my-zsh"
	boot shell
	assert_called "clone.*zsh-syntax-highlighting"
	assert_called "clone.*zsh-autosuggestions"
}

test_shell_skips_chsh_when_shell_already_zsh() {
	stub_user_shell
	stub_git_clone
	stub_brew_prefix
	mkdir -p "$HOME/.oh-my-zsh"
	export SHELL=/bin/bash USER_SHELL="$FAKE_PREFIX/bin/zsh"
	boot shell
	assert_called "brew --prefix"
	assert_not_called "chsh"
}

test_shell_runs_chsh_with_brew_zsh_when_shell_differs() {
	stub_user_shell
	stub_git_clone
	stub_brew_prefix
	mkdir -p "$HOME/.oh-my-zsh"
	export SHELL=/bin/bash
	boot shell
	assert_called "chsh -s $FAKE_PREFIX/bin/zsh"
}

test_skills_clones_over_ssh_when_missing() {
	stub_git_clone
	boot skills
	assert_called "clone git@github.com:Thurmann/skills.git"
	assert_not_called "https://"
}

test_skills_skips_clone_when_repo_present() {
	stub_git_clone
	stub python3
	mkdir -p "$HOME/workspace/skills/.git"
	boot skills
	assert_called "python3"
	assert_not_called "clone"
}

test_init_creates_workspace_dir() {
	boot init
	assert_eq "$BOOT_RC" 0 "exit code"
	[ -d "$HOME/workspace" ] || _fail "HOME/workspace was not created"
}

test_macos_runs_defaults_write() {
	boot macos
	assert_called "defaults write"
}

run_tests
