#!/usr/bin/env bash
# The mise step links the global mise config itself, so it works without the symlink step,
# and the config covers every SDK that sdkman used to provide.
. "$(dirname "$0")/lib.sh"

boot_mise() {
	bash "$REPO_DIR/bootstrap.sh" -y mise </dev/null >"$SANDBOX/boot.out" 2>&1
}

test_mise_step_links_global_config_before_installing() {
	stub mise 'if [ "$1" = install ]; then [ -L "$HOME/.config/mise/config.toml" ] \
		&& echo "linked-before-install" >>"$CALLS_LOG"; fi; true'
	boot_mise || _fail "bootstrap mise failed: $(tail -5 "$SANDBOX/boot.out")"
	assert_link "$HOME/.config/mise/config.toml" "$REPO_DIR/.config/mise/config.toml"
	assert_called "mise install"
	assert_called "linked-before-install"
}

test_mise_step_backs_up_an_existing_real_config() {
	mkdir -p "$HOME/.config/mise"
	echo '[tools]' >"$HOME/.config/mise/config.toml"
	boot_mise || _fail "bootstrap mise failed: $(tail -5 "$SANDBOX/boot.out")"
	assert_link "$HOME/.config/mise/config.toml" "$REPO_DIR/.config/mise/config.toml"
	local backups=("$HOME"/.config/mise/config.toml.*.bak)
	[ -f "${backups[0]}" ] || _fail "no backup of the old config"
	assert_contains "${backups[0]}" '^\[tools\]$'
}

test_mise_config_provides_java_25_and_scala() {
	assert_contains "$REPO_DIR/.config/mise/config.toml" 'temurin-25'
	assert_contains "$REPO_DIR/.config/mise/config.toml" '^scala = '
}

test_java25_alias_switches_with_mise_in_zsh_bash_and_fish() {
	assert_contains "$REPO_DIR/.aliases" "^alias java25='mise shell java@temurin-25'"
	assert_contains "$REPO_DIR/.config/fish/alias.fish" "^alias java25 'mise shell java@temurin-25'"
}

test_mise_config_provides_java_27() {
	assert_contains "$REPO_DIR/.config/mise/config.toml" '"temurin-27"'
}

test_java27_alias_switches_with_mise_in_zsh_bash_and_fish() {
	assert_contains "$REPO_DIR/.aliases" "^alias java27='mise shell java@temurin-27'"
	assert_contains "$REPO_DIR/.config/fish/alias.fish" "^alias java27 'mise shell java@temurin-27'"
}

run_tests
