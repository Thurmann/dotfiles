#!/usr/bin/env bash
# The cheat config and personal cheatsheets live in the repo and are linked into
# ~/.config/cheat; the eza aliases ez, ezt and ezd exist for zsh, bash and fish.
. "$(dirname "$0")/lib.sh"

CHEAT_DIR=".config/cheat"
SHEETS_DIR="$CHEAT_DIR/cheatsheets/personal"

boot_symlink() {
	bash "$REPO_DIR/bootstrap.sh" -y symlink </dev/null >"$SANDBOX/boot.out" 2>&1 \
		|| _fail "bootstrap symlink failed: $(tail -5 "$SANDBOX/boot.out")"
}

# Runs the real cheat against the sandbox HOME, so only the linked config is read.
run_cheat() {
	command -v cheat >/dev/null 2>&1 || _fail "cheat is not installed (brew 'cheat' in the Brewfile)"
	env -u XDG_CONFIG_HOME -u CHEAT_CONFIG_PATH -u CHEAT_USE_FZF cheat "$@"
}

# alias_value NAME: the alias as bash prints it after loading .aliases.
alias_value() {
	bash -c 'shopt -s expand_aliases; . "$REPO_DIR/.aliases"; alias "$1"' _ "$1" 2>&1
}

test_symlink_links_cheat_config() {
	boot_symlink
	assert_link "$HOME/$CHEAT_DIR/conf.yml" "$REPO_DIR/$CHEAT_DIR/conf.yml"
}

test_symlink_links_personal_cheatsheets() {
	boot_symlink
	assert_link "$HOME/$SHEETS_DIR" "$REPO_DIR/$SHEETS_DIR"
}

test_cheat_lists_every_personal_sheet() {
	boot_symlink
	run_cheat -l -t personal >"$SANDBOX/list.txt" 2>&1 || _fail "cheat -l failed: $(cat "$SANDBOX/list.txt")"
	local sheet
	for sheet in az kubectl gh git ssh keyboard; do
		assert_contains "$SANDBOX/list.txt" "^$sheet "
	done
}

# assert_sheet_has SHEET TEXT: `cheat SHEET` prints a line containing TEXT.
assert_sheet_has() {
	run_cheat "$1" >"$SANDBOX/$1.txt" 2>&1 || _fail "cheat $1 failed: $(cat "$SANDBOX/$1.txt")"
	assert_contains "$SANDBOX/$1.txt" "$2"
}

test_az_sheet_shows_aks_credentials() {
	boot_symlink
	assert_sheet_has az 'az aks get-credentials'
}

test_kubectl_sheet_shows_logs_follow() {
	boot_symlink
	assert_sheet_has kubectl 'kubectl -n <namespace> logs deploy/<deployment> -f'
}

test_gh_sheet_shows_pr_create() {
	boot_symlink
	assert_sheet_has gh 'gh pr create'
}

test_git_sheet_shows_ssh_signing() {
	boot_symlink
	assert_sheet_has git 'git config --global gpg.format ssh'
}

test_ssh_sheet_shows_ed25519_keygen() {
	boot_symlink
	assert_sheet_has ssh 'ssh-keygen -t ed25519'
}

test_keyboard_sheet_shows_function_row() {
	boot_symlink
	assert_sheet_has keyboard 'F3    Mission Control'
}

test_keyboard_sheet_is_tagged_keyboard_and_shortcuts() {
	boot_symlink
	local tag
	for tag in keyboard shortcuts; do
		run_cheat -l -t "$tag" >"$SANDBOX/$tag.txt" 2>&1 || _fail "cheat -l -t $tag failed: $(cat "$SANDBOX/$tag.txt")"
		assert_contains "$SANDBOX/$tag.txt" "^keyboard "
	done
}

test_ez_alias_is_a_plain_long_listing() {
	assert_eq "$(alias_value ez)" "alias ez='eza -lah'"
	assert_contains "$REPO_DIR/.config/fish/alias.fish" "^alias ez 'eza -lah'$"
}

test_ezt_alias_lists_two_levels() {
	assert_eq "$(alias_value ezt)" "alias ezt='eza -laTh --level=2 --git --icons'"
	assert_contains "$REPO_DIR/.config/fish/alias.fish" "^alias ezt 'eza -laTh --level=2 --git --icons'$"
}

test_ezd_alias_lists_without_level_limit() {
	assert_eq "$(alias_value ezd)" "alias ezd='eza -laTh --git --icons'"
	assert_contains "$REPO_DIR/.config/fish/alias.fish" "^alias ezd 'eza -laTh --git --icons'$"
}

run_tests
