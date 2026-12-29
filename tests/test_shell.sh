#!/usr/bin/env bash
# Static and sandboxed checks of the shell, fish, mise and tool-config files.
. "$(dirname "$0")/lib.sh"

SHELL_FILES=".zshrc .zshenv .zprofile .bash_profile .exports .config/fish/config.fish
.config/fish/alias.fish .config/fish/export.fish"

# Every shell config file, as paths under REPO_DIR (fish files included).
all_config_files() {
	local f
	for f in $SHELL_FILES; do
		echo "$REPO_DIR/$f"
	done
}

# characterization: syntax checks of the current files; they must keep passing.
test_bash_files_pass_bash_syntax_check() {
	local f
	for f in .bash_profile .exports .aliases .functions bootstrap.sh; do
		bash -n "$REPO_DIR/$f" || _fail "bash -n failed for $f"
	done
}

# characterization
test_zsh_files_pass_zsh_syntax_check() {
	local f
	for f in .zshrc .zshenv .zprofile; do
		zsh -n "$REPO_DIR/$f" || _fail "zsh -n failed for $f"
	done
}

# characterization
test_fish_files_pass_fish_syntax_check() {
	if ! command -v fish >/dev/null 2>&1; then
		echo "  skip: fish not installed"
		return 0
	fi
	local f
	for f in "$REPO_DIR"/.config/fish/*.fish; do
		fish -n "$f" || _fail "fish -n failed for $f"
	done
}

test_configs_do_not_reference_sdkman() {
	local f
	for f in $(all_config_files); do
		! grep -qi sdkman "$f" || _fail "$f mentions sdkman"
	done
}

test_configs_have_no_hardcoded_user_home_paths() {
	local f
	for f in $(all_config_files); do
		! grep -qF "/Users/" "$f" || _fail "$f contains a /Users/ path"
	done
}

test_zshenv_does_not_source_aliases_or_functions() {
	assert_not_contains "$REPO_DIR/.zshenv" 'source.*\.aliases'
	assert_not_contains "$REPO_DIR/.zshenv" 'source.*\.functions'
}

test_zshrc_sources_functions_and_aliases() {
	local name
	for name in functions aliases; do
		grep -Eq "(source|\.)[[:space:]].*\.$name" "$REPO_DIR/.zshrc" ||
			_fail ".zshrc does not source ~/.$name"
	done
}

test_bash_profile_has_no_usr_local_z_sh_path() {
	assert_not_contains "$REPO_DIR/.bash_profile" '/usr/local/etc/profile.d/z.sh'
}

test_bootstrap_does_not_hardcode_usr_local_zsh_for_chsh() {
	assert_not_contains "$REPO_DIR/bootstrap.sh" 'chsh -s /usr/local/bin/zsh'
}

test_fish_config_has_no_bare_java11_line() {
	assert_not_contains "$REPO_DIR/.config/fish/config.fish" '^[[:space:]]*java11[[:space:]]*$'
}

test_mise_config_lists_temurin_jdks() {
	local jdk
	assert_file "$REPO_DIR/.config/mise/config.toml"
	for jdk in temurin-21 temurin-17 temurin-11; do
		assert_contains "$REPO_DIR/.config/mise/config.toml" "$jdk"
	done
}

test_java_aliases_use_mise() {
	local n line
	for n in 11 17 21; do
		line="$(grep "^alias java$n=" "$REPO_DIR/.aliases" || true)"
		case "$line" in
		*mise*) ;;
		*) _fail "java$n alias does not use mise: [$line]" ;;
		esac
	done
}

test_functions_has_no_sdk_list() {
	assert_not_contains "$REPO_DIR/.functions" 'sdk-list'
}

test_exports_sources_local_overrides_file() {
	echo 'export MARKER=from-local' >"$HOME/.exports.local"
	local out
	out="$(bash -c '. "$1"; echo "$MARKER"' _ "$REPO_DIR/.exports")"
	assert_eq "$out" "from-local" "MARKER from ~/.exports.local"
}

test_exports_local_example_file_exists() {
	assert_file "$REPO_DIR/exports.local.example"
}

test_zshenv_loads_cleanly_without_optional_files() {
	local rc=0
	zsh -f -c 'source "$1"' zsh "$REPO_DIR/.zshenv" >"$SANDBOX/zshenv.out" 2>&1 || rc=$?
	assert_eq "$rc" 0 "exit code"
	assert_eq "$(cat "$SANDBOX/zshenv.out")" "" "error output"
}

test_shellcheck_passes_for_bootstrap() {
	if command -v shellcheck >/dev/null 2>&1; then
		shellcheck -S warning "$REPO_DIR/bootstrap.sh" || _fail "shellcheck reported warnings"
		return 0
	fi
	unstub docker
	if command -v docker >/dev/null 2>&1 &&
		docker image inspect koalaman/shellcheck:stable >/dev/null 2>&1; then
		docker run --rm -v "$REPO_DIR:/mnt:ro" -w /mnt koalaman/shellcheck:stable \
			-S warning bootstrap.sh || _fail "shellcheck reported warnings"
		return 0
	fi
	echo "  skip: neither shellcheck nor a local koalaman/shellcheck image is available"
}

# itc (as in "clear") replaces the current iTerm2 window with a fresh "coding" one; itr (as in
# "restore", like `it2 window arrange restore`) opens the arrangement in a new window.
test_itc_replaces_the_current_iterm2_window() {
	bash -c '. "$REPO_DIR/.functions"; . "$REPO_DIR/.aliases"; declare -f itc' >"$SANDBOX/itc.txt" 2>&1 \
		|| _fail "itc is not a function"
	assert_contains "$SANDBOX/itc.txt" 'session close'
	assert_contains "$SANDBOX/itc.txt" 'arrange restore coding'
}

test_itr_opens_the_coding_arrangement_in_a_new_window() {
	bash -c 'shopt -s expand_aliases; . "$REPO_DIR/.functions"; . "$REPO_DIR/.aliases"; alias itr' \
		>"$SANDBOX/itr.txt" 2>&1 || _fail "itr is not an alias"
	assert_contains "$SANDBOX/itr.txt" 'window arrange restore coding'
	assert_not_contains "$SANDBOX/itr.txt" 'session close'
}

# A stub practice echoes its arguments, so the alias's expansion is observable.
test_prl_starts_practice_with_explain_show_answer_and_one_try() {
	local out
	out="$(bash -c 'shopt -s expand_aliases; practice() { echo "practice $*"; }; . "$REPO_DIR/.aliases"
prl example.json' 2>&1)"
	assert_eq "$out" "practice -xst 1 example.json"
}

test_fish_prl_starts_practice_with_explain_show_answer_and_one_try() {
	command -v fish >/dev/null 2>&1 || _fail "fish is not installed"
	local out
	out="$(fish --no-config -c 'function practice; echo practice $argv; end
source $argv[1]; prl example.json' "$REPO_DIR/.config/fish/alias.fish" 2>&1)"
	assert_eq "$out" "practice -xst 1 example.json"
}

test_prld_adds_the_full_report_to_prl() {
	local out
	out="$(bash -c 'shopt -s expand_aliases; practice() { echo "practice $*"; }; . "$REPO_DIR/.aliases"
prld example.json' 2>&1)"
	assert_eq "$out" "practice -xsDt 1 example.json"
}

test_fish_prld_adds_the_full_report_to_prl() {
	command -v fish >/dev/null 2>&1 || _fail "fish is not installed"
	local out
	out="$(fish --no-config -c 'function practice; echo practice $argv; end
source $argv[1]; prld example.json' "$REPO_DIR/.config/fish/alias.fish" 2>&1)"
	assert_eq "$out" "practice -xsDt 1 example.json"
}

run_tests
