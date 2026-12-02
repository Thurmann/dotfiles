#!/usr/bin/env bash
# Specifies scripts/intellij.sh and scripts/iterm2.py. Every side-effecting
# tool is a stub from lib.sh.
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

run_tests
