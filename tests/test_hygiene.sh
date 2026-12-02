#!/usr/bin/env bash
# Repository hygiene: no secrets or personal data in tracked files, and the
# content of the config files this overhaul corrects.
. "$(dirname "$0")/lib.sh"

# lib.sh's _fail only returns 1, and run_tests calls each test as `cd && test`
# where errexit is ignored, so a mid-test failure would be masked. Exit the
# test subshell instead, so the first failed assertion is the test's result.
_fail() {
	echo "  assertion failed: $*" >&2
	exit 1
}

GITCONFIG="$REPO_DIR/git/.gitconfig"
SSH_CONFIG="$REPO_DIR/ssh/config"
GH_CONFIG="$REPO_DIR/.config/gh/config.yml"
IDEAVIM="$REPO_DIR/.ideavimrc"
GHOSTTY="$REPO_DIR/.config/ghostty/config"
BREWFILE="$REPO_DIR/Brewfile"

# assert_match FILE ERE: some line of FILE matches the extended regex.
assert_match() {
	[ -f "$1" ] || _fail "missing $1"
	grep -Eq -- "$2" "$1" || _fail "$1 has no line matching [$2]"
}

# assert_no_match FILE ERE: no line of FILE matches the extended regex.
assert_no_match() {
	[ -f "$1" ] || _fail "missing $1"
	! grep -Eq -- "$2" "$1" || _fail "$1 has a line matching [$2]"
}

# no_tracked_match ERE [PATHSPEC...]: fails if a tracked file matches; prints names only.
no_tracked_match() {
	local hits
	git -C "$REPO_DIR" rev-parse --git-dir >/dev/null 2>&1 || _fail "$REPO_DIR is not a git repo"
	hits="$(git -C "$REPO_DIR" grep -I -l -E -e "$1" -- "${@:2}" 2>/dev/null || true)"
	[ -z "$hits" ] || _fail "tracked files match [$1]: $(echo "$hits" | tr '\n' ' ')"
}

# mapping_lines LHS FILE: the ideavimrc mapping lines for LHS.
mapping_lines() {
	grep -E "^[[:space:]]*[a-z]*map[[:space:]]+$1[[:space:]]" "$2" || true
}

# ---- secrets and personal data ---------------------------------------------

# characterization: already holds on the current tree; guards against regressions.
test_no_tracked_gmail_address() {
	no_tracked_match '[A-Za-z0-9._%+-]+@gmail[.]com'
}

# characterization: already holds on the current tree; guards against regressions.
test_no_tracked_github_oauth_token() {
	no_tracked_match 'gh[o]_'
}

# characterization: already holds on the current tree; guards against regressions.
test_no_tracked_github_personal_token() {
	no_tracked_match 'gh[p]_'
}

# characterization: already holds on the current tree; guards against regressions.
test_no_tracked_openssh_private_key() {
	no_tracked_match 'BEGIN OPENSSH PRIVATE[ ]KEY'
}

test_no_tracked_users_home_path_outside_tests() {
	no_tracked_match '/Use[r]s/' ':!tests'
}

# ---- git and SSH -------------------------------------------------------------

test_gitconfig_include_is_last_section() {
	assert_file "$GITCONFIG"
	assert_eq "$(grep '^\[' "$GITCONFIG" | tail -1)" "[include]"
	sed -n '/^\[include\]/,$p' "$GITCONFIG" >"$SANDBOX/include.txt"
	assert_match "$SANDBOX/include.txt" '^[[:space:]]*path[[:space:]]*=[[:space:]]*~/[.]gitconfig[.]local'
}

test_gitconfig_has_no_user_section() {
	assert_no_match "$GITCONFIG" '^\[user\]'
}

test_gitconfig_has_no_credential_helper() {
	assert_no_match "$GITCONFIG" 'credential'
}

test_gitconfig_defines_lg_alias() {
	assert_match "$GITCONFIG" '^[[:space:]]*lg[[:space:]]*='
}

test_gitconfig_defines_sbr_alias() {
	assert_match "$GITCONFIG" '^[[:space:]]*sbr[[:space:]]*='
}

test_gitconfig_default_branch_is_main() {
	assert_match "$GITCONFIG" 'defaultBranch[[:space:]]*=[[:space:]]*main'
}

test_git_ignore_file_exists() {
	assert_file "$REPO_DIR/git/ignore"
}

test_ssh_config_first_directive_is_ignore_unknown_usekeychain() {
	assert_file "$SSH_CONFIG"
	assert_eq "$(grep -Ev '^[[:space:]]*(#|$)' "$SSH_CONFIG" | head -1)" \
		"IgnoreUnknown UseKeychain"
}

test_ssh_github_host_uses_githubkey() {
	assert_file "$SSH_CONFIG"
	awk '/^[[:space:]]*Host[[:space:]]/ { on = ($2 == "github.com") } on' "$SSH_CONFIG" \
		>"$SANDBOX/gh-block.txt"
	assert_match "$SANDBOX/gh-block.txt" \
		'^[[:space:]]*IdentityFile[[:space:]]+~/[.]ssh/githubkey[[:space:]]*$'
}

test_ssh_config_has_no_private_key() {
	assert_no_match "$SSH_CONFIG" 'PRIVATE[ ]KEY'
}

test_gh_config_uses_ssh_git_protocol() {
	assert_match "$GH_CONFIG" '^git_protocol:[[:space:]]*ssh[[:space:]]*$'
}

# ---- .ideavimrc -------------------------------------------------------------

test_ideavimrc_uses_number_relativenumber() {
	assert_match "$IDEAVIM" '^set number relativenumber'
}

test_ideavimrc_has_no_linenumber() {
	assert_no_match "$IDEAVIM" 'set linenumber'
}

test_ideavimrc_has_no_resharper_reference() {
	assert_no_match "$IDEAVIM" 'ReSharper'
}

test_ideavimrc_has_no_multiple_cursors_plugin() {
	assert_no_match "$IDEAVIM" 'terryma/vim-multiple-cursors'
}

test_ideavimrc_uses_builtin_multiple_cursors() {
	assert_match "$IDEAVIM" '^set multiple-cursors'
}

test_ideavimrc_maps_leader_gb_exactly_once() {
	local count
	count="$(mapping_lines '<leader>gb' "$IDEAVIM" | wc -l | tr -d ' ')"
	assert_eq "$count" 1
}

# characterization: already holds on the current tree; guards against regressions.
test_ideavimrc_leader_gb_runs_git_branches() {
	mapping_lines '<leader>gb' "$IDEAVIM" >"$SANDBOX/gb.txt"
	assert_match "$SANDBOX/gb.txt" 'Git[.]Branches'
}

test_ideavimrc_leader_gp_goes_back() {
	mapping_lines '<leader>gp' "$IDEAVIM" >"$SANDBOX/gp.txt"
	assert_match "$SANDBOX/gp.txt" 'Back([^A-Za-z]|$)'
}

test_ideavimrc_leader_gn_goes_forward() {
	mapping_lines '<leader>gn' "$IDEAVIM" >"$SANDBOX/gn.txt"
	assert_match "$SANDBOX/gn.txt" 'Forward([^A-Za-z]|$)'
}

# characterization: already holds on the current tree; guards against regressions.
test_ideavimrc_uses_goto_next_error() {
	assert_match "$IDEAVIM" 'GotoNextError'
}

test_ideavimrc_uses_goto_previous_error() {
	assert_match "$IDEAVIM" 'GotoPreviousError'
}

# ---- ghostty ----------------------------------------------------------------

test_ghostty_config_exists() {
	assert_file "$GHOSTTY"
}

test_ghostty_font_family_is_monaco() {
	assert_match "$GHOSTTY" '^font-family[[:space:]]*=[[:space:]]*Monaco[[:space:]]*$'
}

test_ghostty_font_size_is_12() {
	assert_match "$GHOSTTY" '^font-size[[:space:]]*=[[:space:]]*12[[:space:]]*$'
}

test_ghostty_background_and_foreground_colors() {
	assert_match "$GHOSTTY" '^background[[:space:]]*=[[:space:]]*#?000000[[:space:]]*$'
	assert_match "$GHOSTTY" '^foreground[[:space:]]*=[[:space:]]*#?bbbbbb[[:space:]]*$'
}

test_ghostty_has_sixteen_palette_entries() {
	local n
	n="$(grep -E '^palette[[:space:]]*=[[:space:]]*[0-9]+[[:space:]]*=[[:space:]]*#?[0-9a-fA-F]{6}' \
		"$GHOSTTY" | sed -E 's/^palette[[:space:]]*=[[:space:]]*([0-9]+).*/\1/' |
		sort -u | wc -l | tr -d ' ')"
	assert_eq "$n" 16
}

test_ghostty_ctrl_tab_switches_tab() {
	assert_match "$GHOSTTY" '^keybind[[:space:]]*=[[:space:]]*ctrl\+tab[[:space:]]*=[[:space:]]*next_tab'
}

test_ghostty_config_validates_when_ghostty_is_installed() {
	local bin=/Applications/Ghostty.app/Contents/MacOS/ghostty
	assert_file "$GHOSTTY"
	if [ ! -x "$bin" ]; then
		echo "skipped: $bin not installed"
		return 0
	fi
	"$bin" +validate-config --config-file="$GHOSTTY"
}

# ---- Brewfile and install scripts ---------------------------------------------

test_brewfile_has_no_homebrew_cask_tap() {
	assert_no_match "$BREWFILE" 'tap .homebrew/cask'
}

test_brewfile_drops_removed_entries() {
	local name
	for name in exa atom sdkman brew-pip ssh-agent; do
		assert_no_match "$BREWFILE" "[\"']${name}[\"']"
	done
}

test_brewfile_lists_mise_eza_ghostty_and_jetbrains_toolbox() {
	local name
	for name in mise eza ghostty jetbrains-toolbox; do
		assert_match "$BREWFILE" "[\"']${name}[\"']"
	done
}

test_brew_install_does_not_use_system_ruby() {
	assert_no_match "$REPO_DIR/brew-install.sh" '/usr/bin/ruby'
}

test_shellcheck_passes_on_helper_scripts() {
	local files=(scripts/github.sh scripts/intellij.sh macos-defaults.sh brew-install.sh)
	unstub docker
	if command -v shellcheck >/dev/null 2>&1; then
		(cd "$REPO_DIR" && shellcheck -S warning "${files[@]}")
	elif docker info >/dev/null 2>&1; then
		docker run --rm -v "$REPO_DIR:/mnt:ro" -w /mnt koalaman/shellcheck:stable \
			-S warning "${files[@]}"
	else
		echo "skipped: neither shellcheck nor a running docker is available"
	fi
}

# ---- other tracked files ----------------------------------------------------

test_nvim_lsp_config_exists() {
	assert_file "$REPO_DIR/nvim/lua/plugins/lsp.lua"
}

test_zed_settings_exists() {
	assert_file "$REPO_DIR/.config/zed/settings.json"
}

test_claude_settings_is_json_with_model() {
	assert_file "$REPO_DIR/claude/settings.json"
	python3 -c 'import json, sys; assert "model" in json.load(open(sys.argv[1]))' \
		"$REPO_DIR/claude/settings.json"
}

test_postgrest_script_has_no_hardcoded_secret() {
	assert_no_match "$REPO_DIR/postgrest.sh" 'hemmeligheten'
}

test_readme_does_not_name_a_person() {
	assert_no_match "$REPO_DIR/readme.md" 'Vegard'
}

test_iterm2_plist_parses_with_coding_arrangement() {
	local f="$REPO_DIR/iterm2/com.googlecode.iterm2.plist"
	assert_file "$f"
	python3 -c 'import plistlib, sys
d = plistlib.load(open(sys.argv[1], "rb"))
assert "coding" in d["Window Arrangements"]' "$f"
}

test_iterm2_plist_has_no_aitermapi_key() {
	assert_no_match "$REPO_DIR/iterm2/com.googlecode.iterm2.plist" 'AITermAPI'
}

run_tests
