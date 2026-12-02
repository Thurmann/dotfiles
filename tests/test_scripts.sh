#!/usr/bin/env bash
# Specifies scripts/github.sh, scripts/intellij.sh, scripts/iterm2.py and
# macos-defaults.sh. Every side-effecting tool is a stub from lib.sh.
. "$(dirname "$0")/lib.sh"

# lib.sh's _fail only returns 1, and run_tests calls each test as `cd && test`
# where errexit is ignored, so a mid-test failure would be masked. Exit the
# test subshell instead, so the first failed assertion is the test's result.
_fail() {
	echo "  assertion failed: $*" >&2
	exit 1
}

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

# ---- scripts/intellij.sh ----------------------------------------------------

# make_jb VERSION...: creates IntelliJIdea<VERSION> dirs in the sandbox.
make_jb() {
	local v
	for v in "$@"; do mkdir -p "$SANDBOX/jb/IntelliJIdea$v"; done
}

# run_intellij ARGS: runs intellij.sh against the sandbox; sets IJ_STATUS.
run_intellij() {
	assert_file "$REPO_DIR/scripts/intellij.sh"
	set +e
	JETBRAINS_CONFIG_ROOT="$SANDBOX/jb" bash "$REPO_DIR/scripts/intellij.sh" "$@" \
		>"$SANDBOX/intellij.out" 2>&1
	IJ_STATUS=$?
	set -e
}

# intellij_files: relative paths of every file under intellij/config.
intellij_files() {
	[ -d "$REPO_DIR/intellij/config" ] || _fail "missing intellij/config/"
	(cd "$REPO_DIR/intellij/config" && find . -type f | sed 's|^\./||')
}

test_intellij_install_copies_config_into_newest_dir() {
	local rel
	make_jb 2025.3 2026.3; run_intellij install
	intellij_files >"$SANDBOX/rels.txt"
	[ -s "$SANDBOX/rels.txt" ] || _fail "intellij/config has no files"
	while IFS= read -r rel; do
		assert_file "$SANDBOX/jb/IntelliJIdea2026.3/$rel"
	done <"$SANDBOX/rels.txt"
}

test_intellij_install_leaves_older_dir_untouched() {
	make_jb 2025.3 2026.3; run_intellij install
	[ -n "$(ls -A "$SANDBOX/jb/IntelliJIdea2026.3")" ] || _fail "nothing installed"
	assert_eq "$(ls -A "$SANDBOX/jb/IntelliJIdea2025.3")" ""
}

test_intellij_install_backs_up_differing_file() {
	local t="$SANDBOX/jb/IntelliJIdea2026.3" bak
	make_jb 2026.3; mkdir -p "$t/options"; echo "local edits" >"$t/options/ui.lnf.xml"
	run_intellij install
	bak="$(ls "$t"/options/ui.lnf.xml.*.bak 2>/dev/null | head -1)"
	assert_file "$bak"
	assert_contains "$bak" "local edits"
}

test_intellij_install_skips_backup_for_identical_file() {
	local t="$SANDBOX/jb/IntelliJIdea2026.3"
	assert_file "$REPO_DIR/intellij/config/options/ui.lnf.xml"
	make_jb 2026.3; mkdir -p "$t/options"
	cp "$REPO_DIR/intellij/config/options/ui.lnf.xml" "$t/options/"
	run_intellij install
	assert_eq "$(find "$t/options" -name '*.bak' | wc -l | tr -d ' ')" 0
}

test_intellij_install_runs_idea_installplugins_with_plugin_ids() {
	local ids
	assert_file "$REPO_DIR/intellij/plugins.txt"
	make_jb 2026.3; run_intellij install
	ids="$(grep -Ev '^[[:space:]]*(#|$)' "$REPO_DIR/intellij/plugins.txt" | tr '\n' ' ')"
	assert_call_line "idea installPlugins ${ids% }"
}

test_intellij_install_without_idea_prints_plugin_ids_and_exits_zero() {
	assert_file "$REPO_DIR/intellij/plugins.txt"
	make_jb 2026.3; hide_command idea; run_intellij install
	assert_eq "$IJ_STATUS" 0
	assert_contains "$SANDBOX/intellij.out" "IdeaVIM"
	assert_contains "$SANDBOX/intellij.out" "eu.theblob42.idea.whichkey"
}

test_intellij_install_without_jetbrains_dir_exits_zero_with_message() {
	mkdir -p "$SANDBOX/jb"; run_intellij install
	assert_eq "$IJ_STATUS" 0
	[ -s "$SANDBOX/intellij.out" ] || _fail "no message printed"
}

test_intellij_export_copies_config_back_into_copied_repo() {
	cp -R "$REPO_DIR" "$SANDBOX/repo"
	assert_file "$SANDBOX/repo/scripts/intellij.sh"
	assert_file "$REPO_DIR/intellij/config/options/ui.lnf.xml"
	mkdir -p "$SANDBOX/jb/IntelliJIdea2026.3/options"
	echo "EXPORTED-MARK" >"$SANDBOX/jb/IntelliJIdea2026.3/options/ui.lnf.xml"
	JETBRAINS_CONFIG_ROOT="$SANDBOX/jb" bash "$SANDBOX/repo/scripts/intellij.sh" export \
		>"$SANDBOX/intellij.out" 2>&1
	assert_contains "$SANDBOX/repo/intellij/config/options/ui.lnf.xml" "EXPORTED-MARK"
	assert_no_match "$REPO_DIR/intellij/config/options/ui.lnf.xml" "EXPORTED-MARK"
}

test_intellij_rejects_unknown_argument() {
	make_jb 2026.3; run_intellij bogus
	assert_eq "$IJ_STATUS" 1
}

test_intellij_plugin_list_exists() {
	assert_file "$REPO_DIR/intellij/plugins.txt"
}

test_intellij_macos_keymap_is_named_christian_macos() {
	local f="$REPO_DIR/intellij/config/keymaps/Christian macOS.xml"
	assert_file "$f"
	assert_contains "$f" 'name="Christian macOS"'
}

test_intellij_active_keymap_references_christian_macos() {
	assert_contains "$REPO_DIR/intellij/config/options/mac/keymap.xml" "Christian macOS"
}

test_intellij_settings_zip_is_removed() {
	assert_no_file "$REPO_DIR/intellij_settings.zip"
}

# ---- scripts/iterm2.py -------------------------------------------------------

# make_plist FILE EXPR: writes an XML plist of the Python value EXPR; `home` is $HOME.
make_plist() {
	python3 -c '
import os, plistlib, sys
home = os.environ["HOME"]
with open(sys.argv[1], "wb") as f:
    plistlib.dump(eval(sys.argv[2]), f)' "$1" "$2"
}

# plist_dump FILE: prints the parsed plist as text, for grep.
plist_dump() {
	python3 -c 'import plistlib, sys; print(plistlib.load(open(sys.argv[1], "rb")))' "$1"
}

# run_iterm ARGS: runs iterm2.py; sets IT_STATUS.
run_iterm() {
	assert_file "$REPO_DIR/scripts/iterm2.py"
	set +e
	python3 "$REPO_DIR/scripts/iterm2.py" "$@" >"$SANDBOX/iterm.out" 2>&1
	IT_STATUS=$?
	set -e
}

# run_iterm_export: export from a live-prefs fixture; parsed result in out.txt.
run_iterm_export() {
	make_plist "$SANDBOX/current.plist" \
		'{"New Bookmarks": [{"Working Directory": home + "/workspace"}],
		  "AITermAPI": {"Enabled": True}, "NoSyncInstallationId": "abc"}'
	stub defaults 'case "$1" in export) cp "$SANDBOX/current.plist" "$3" ;; esac'
	run_iterm export --file "$SANDBOX/out.plist"
	assert_eq "$IT_STATUS" 0
	assert_file "$SANDBOX/out.plist"
	plist_dump "$SANDBOX/out.plist" >"$SANDBOX/out.txt"
}

test_iterm2_export_keeps_new_bookmarks() {
	run_iterm_export; assert_contains "$SANDBOX/out.txt" "New Bookmarks"
}

test_iterm2_export_replaces_home_with_placeholder() {
	run_iterm_export
	assert_contains "$SANDBOX/out.txt" "@HOME@/workspace"
	assert_no_match "$SANDBOX/out.txt" "$HOME"
}

test_iterm2_export_drops_non_allowlisted_keys() {
	run_iterm_export
	assert_no_match "$SANDBOX/out.txt" "AITermAPI"
	assert_no_match "$SANDBOX/out.txt" "NoSyncInstallationId"
}

# setup_iterm_import: live prefs hold a machine-local key; the repo file holds
# the @HOME@ placeholder. defaults export/import are recorded in the sandbox.
setup_iterm_import() {
	export IT_IMPORTED="$SANDBOX/imported.plist"
	make_plist "$SANDBOX/current.plist" \
		'{"NoSyncInstallationId": "local-123", "New Bookmarks": []}'
	make_plist "$SANDBOX/repo.plist" \
		'{"New Bookmarks": [{"Working Directory": "@HOME@/workspace"}]}'
	stub defaults 'case "$1" in
	export) cp "$SANDBOX/current.plist" "$3" ;;
	import) cp "$3" "$IT_IMPORTED" ;;
esac'
}

# run_iterm_import: import while iTerm2 is closed; parsed result in imp.txt.
run_iterm_import() {
	setup_iterm_import
	stub pgrep 'exit 1'
	run_iterm import --file "$SANDBOX/repo.plist"
	assert_file "$IT_IMPORTED"
	plist_dump "$IT_IMPORTED" >"$SANDBOX/imp.txt"
}

test_iterm2_import_refuses_while_iterm_runs() {
	setup_iterm_import
	run_iterm import --file "$SANDBOX/repo.plist"
	assert_eq "$IT_STATUS" 2
	assert_contains "$SANDBOX/iterm.out" "--force"
	assert_not_called "defaults import"
}

test_iterm2_import_calls_defaults_import_when_closed() {
	setup_iterm_import; stub pgrep 'exit 1'
	run_iterm import --file "$SANDBOX/repo.plist"
	assert_called "defaults import com.googlecode.iterm2"
}

test_iterm2_import_replaces_home_placeholder() {
	run_iterm_import
	assert_contains "$SANDBOX/imp.txt" "$HOME/workspace"
	assert_no_match "$SANDBOX/imp.txt" "@HOME@"
}

test_iterm2_import_preserves_non_allowlisted_keys() {
	run_iterm_import; assert_contains "$SANDBOX/imp.txt" "local-123"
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
