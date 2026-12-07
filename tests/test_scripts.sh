#!/usr/bin/env bash
# Specifies scripts/github.sh, scripts/intellij.sh, scripts/iterm2.py and
# macos-defaults.sh. Every side-effecting tool is a stub from lib.sh.
. "$(dirname "$0")/lib.sh"

export KEY_BODY="AAAAC3NzaC1lZDI1NTE5AAAAIFIXTUREKEYBODY"

# assert_call_line LINE: some logged call is exactly LINE.
assert_call_line() {
	grep -qxF -- "$1" "$CALLS_LOG" || _fail "no call [$1]; calls: $(tr '\n' ';' <"$CALLS_LOG")"
}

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

# ---- scripts/github.sh ------------------------------------------------------

GH_STUB='
case "$*" in
	"auth status"*) [ -e "$GH_FIXTURES/auth-fails" ] && exit 1 ;;
	"ssh-key list"*) cat "$GH_FIXTURES/ssh-keys.txt" ;;
	"ssh-key add"*) [ -e "$GH_FIXTURES/add-fails" ] && exit 1 ;;
	"repo list"*) cat "$GH_FIXTURES/repos.txt" ;;
esac
exit 0'

GIT_STUB='
if [ "$1" = clone ]; then
	for arg; do last="$arg"; done
	mkdir -p "$last"
fi
exit 0'

# Default state: logged in, key pair present and registered, two repos listed.
setup_github() {
	export GH_FIXTURES="$SANDBOX/gh" WORKSPACE="$SANDBOX/ws"
	mkdir -p "$GH_FIXTURES" "$HOME/.ssh"
	echo "ssh-ed25519 $KEY_BODY me@host" >"$HOME/.ssh/githubkey.pub"
	: >"$HOME/.ssh/githubkey"
	echo "github $KEY_BODY" >"$GH_FIXTURES/ssh-keys.txt"
	printf 'alpha\tgit@github.com:me/alpha.git\nbeta\tgit@github.com:me/beta.git\n' \
		>"$GH_FIXTURES/repos.txt"
	stub gh "$GH_STUB"
	stub git "$GIT_STUB"
}

# run_github: runs github.sh; sets GH_STATUS.
run_github() {
	assert_file "$REPO_DIR/scripts/github.sh"
	set +e
	bash "$REPO_DIR/scripts/github.sh" >"$SANDBOX/github.out" 2>&1
	GH_STATUS=$?
	set -e
}

test_github_logs_in_when_auth_status_fails() {
	setup_github; touch "$GH_FIXTURES/auth-fails"; run_github
	assert_called "auth login.*--git-protocol ssh"
}

test_github_skips_login_when_authenticated() {
	setup_github; run_github; assert_not_called "auth login"
}

test_github_sets_global_git_protocol_ssh() {
	setup_github; run_github; assert_call_line "gh config set git_protocol ssh"
}

test_github_sets_github_host_git_protocol_ssh() {
	setup_github; run_github; assert_call_line "gh config set -h github.com git_protocol ssh"
}

test_github_generates_ed25519_key_when_missing() {
	setup_github; rm -f "$HOME/.ssh/githubkey" "$HOME/.ssh/githubkey.pub"
	stub ssh-keygen '
f=""; prev=""
for arg; do [ "$prev" = -f ] && f="$arg"; prev="$arg"; done
echo "ssh-ed25519 $KEY_BODY me@host" >"$f.pub"; : >"$f"'
	run_github
	assert_called "ssh-keygen -t ed25519"
	assert_file "$HOME/.ssh/githubkey"
}

test_github_keeps_existing_key_without_keygen() {
	setup_github; run_github; assert_not_called "ssh-keygen"
}

test_github_uploads_public_key_when_not_registered() {
	setup_github; : >"$GH_FIXTURES/ssh-keys.txt"; run_github
	assert_called "ssh-key add $HOME/.ssh/githubkey.pub"
}

test_github_skips_key_upload_when_already_registered() {
	setup_github; run_github; assert_not_called "ssh-key add"
}

# Regression: with `gh ssh-key list | grep -q` under pipefail, grep exits at the
# first match and a long listing makes gh fail with SIGPIPE, so the registered
# key looked missing and was uploaded again.
test_github_skips_key_upload_when_registered_key_heads_a_long_listing() {
	setup_github
	local i
	for ((i = 0; i < 4000; i++)); do echo "other AAAAC3NzaC1lZDI1NTE5AAAAIOther$i"; done \
		>>"$GH_FIXTURES/ssh-keys.txt"
	# Like the real gh, the listing fails when its reader closes the pipe early.
	stub gh "${GH_STUB/cat \"\$GH_FIXTURES\/ssh-keys.txt\"/exec cat \"\$GH_FIXTURES/ssh-keys.txt\"}"
	run_github; assert_not_called "ssh-key add"
}

test_github_clones_listed_repos_over_ssh() {
	setup_github; run_github
	assert_called "clone git@github.com:me/alpha.git $SANDBOX/ws/alpha$"
	assert_called "clone git@github.com:me/beta.git $SANDBOX/ws/beta$"
}

test_github_skips_existing_repo_directory() {
	setup_github; mkdir -p "$SANDBOX/ws/alpha"; run_github
	assert_not_called "clone git@github.com:me/alpha.git"
	assert_called "clone git@github.com:me/beta.git"
}

test_github_never_clones_over_https() {
	setup_github; run_github
	assert_called "clone git@github.com:me/alpha.git"
	assert_not_called "clone.*https://"
}

test_github_lists_repos_without_archived() {
	setup_github; run_github; assert_called "repo list.*--no-archived"
}

test_github_exits_nonzero_when_a_clone_fails_but_tries_all() {
	setup_github
	stub git 'if [ "$1" = clone ]; then case "$*" in *alpha*) exit 1 ;; esac
for arg; do last="$arg"; done; mkdir -p "$last"; fi; exit 0'
	run_github
	[ "$GH_STATUS" -ne 0 ] || _fail "github.sh exited 0 after a clone failed"
	assert_called "clone git@github.com:me/alpha.git"
	assert_called "clone git@github.com:me/beta.git"
}

# ---- macos-defaults.sh -------------------------------------------------------

# run_macos_defaults: runs the script as Darwin with stubbed defaults and killall.
run_macos_defaults() {
	assert_file "$REPO_DIR/macos-defaults.sh"
	stub uname 'echo Darwin'
	bash "$REPO_DIR/macos-defaults.sh" >"$SANDBOX/macos.out" 2>&1
}

test_macos_defaults_writes_keyboard_and_finder_and_dock_settings() {
	run_macos_defaults
	assert_call_line "defaults write NSGlobalDomain KeyRepeat -int 2"
	assert_call_line "defaults write NSGlobalDomain ApplePressAndHoldEnabled -bool false"
	assert_call_line "defaults write com.apple.finder AppleShowAllFiles -bool true"
	assert_call_line "defaults write com.apple.dock autohide -bool true"
}

test_macos_defaults_sets_screenshot_location_and_creates_it() {
	run_macos_defaults
	assert_call_line "defaults write com.apple.screencapture location -string $HOME/Pictures/Screenshots"
	[ -d "$HOME/Pictures/Screenshots" ] || _fail "screenshot directory not created"
}

test_macos_defaults_restarts_finder_and_dock() {
	run_macos_defaults
	assert_called "^killall .*Finder"
	assert_called "^killall .*Dock"
}

run_tests
