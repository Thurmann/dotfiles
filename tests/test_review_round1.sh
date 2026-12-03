#!/usr/bin/env bash
# Specifies review round 1 (R1..R11): GitHub login scopes, java aliases, iTerm2 runtime keys
# and backups, bootstrap failure reporting, login shell detection, and fish/zsh config.
. "$(dirname "$0")/lib.sh"

# call_line REGEX: line number of the first logged call matching REGEX (empty if none).
call_line() {
	grep -n -- "$1" "$CALLS_LOG" | head -1 | cut -d: -f1
}

# assert_before FIRST SECOND: a call matching FIRST is logged before one matching SECOND.
assert_before() {
	local first second
	first="$(call_line "$1")"
	second="$(call_line "$2")"
	[ -n "$first" ] || _fail "no call [$1]; calls: $(tr '\n' ';' <"$CALLS_LOG")"
	[ -n "$second" ] || _fail "no call [$2]; calls: $(tr '\n' ';' <"$CALLS_LOG")"
	[ "$first" -lt "$second" ] || _fail "[$1] must come before [$2]"
}

# run_script PATH ARGS: runs a script, keeping output in SCRIPT_OUT and status in SCRIPT_RC.
run_script() {
	local script="$1"
	shift
	SCRIPT_OUT="$SANDBOX/script.out"
	SCRIPT_RC=0
	bash "$script" "$@" >"$SCRIPT_OUT" 2>&1 || SCRIPT_RC=$?
}

# boot ARGS: runs bootstrap.sh -y ARGS with stdin closed; sets BOOT_RC and BOOT_OUT.
boot() {
	BOOT_OUT="$SANDBOX/boot.out"
	BOOT_RC=0
	bash "$REPO_DIR/bootstrap.sh" -y "$@" </dev/null >"$BOOT_OUT" 2>&1 || BOOT_RC=$?
}

# boot without any mise from the host: only the stubs and system dirs on PATH, and no Homebrew
# install for load_brew_env to add back. `unstub mise` alone would fall through to a real mise.
boot_without_host_mise() {
	unstub mise
	PATH="$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" BREW_CANDIDATES=/nonexistent boot "$@"
}

# ---- R1: scripts/github.sh requests the admin:public_key scope -------------

GH_AUTH_STUB='
case "$*" in
	"auth status"*)
		[ "$GH_AUTH" = fail ] && exit 1
		echo "$GH_STATUS_TEXT"
		;;
esac
exit 0'

# setup_gh OUTCOME STATUS_TEXT: OUTCOME is ok or fail for "gh auth status"; no keys, no repos.
setup_gh() {
	export GH_AUTH="$1" GH_STATUS_TEXT="$2" WORKSPACE="$SANDBOX/ws"
	stub gh "$GH_AUTH_STUB"
	stub ssh-keygen 'echo "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIR1 me@host" >"$4.pub"; : >"$4"'
}

test_github_login_requests_admin_public_key_scope() {
	setup_gh fail ""
	run_script "$REPO_DIR/scripts/github.sh"
	assert_eq "$SCRIPT_RC" 0 "github.sh exit"
	assert_called "auth login.*admin:public_key"
}

test_github_refreshes_scope_before_key_upload_when_missing() {
	setup_gh ok "Token scopes: 'gist', 'read:org', 'repo'"
	run_script "$REPO_DIR/scripts/github.sh"
	assert_eq "$SCRIPT_RC" 0 "github.sh exit"
	assert_before "gh auth refresh -h github.com -s admin:public_key" "gh ssh-key add"
}

# characterization: no refresh is ever run today.
test_github_skips_scope_refresh_when_status_has_admin_public_key() {
	setup_gh ok "Token scopes: 'admin:public_key', 'gist', 'repo'"
	run_script "$REPO_DIR/scripts/github.sh"
	assert_eq "$SCRIPT_RC" 0 "github.sh exit"
	assert_not_called "auth refresh"
}

# ---- R2: java11/17/21 aliases activate mise in the current shell ----------

# A mise function like mise activation: "shell" output is evaluated in the calling shell.
MISE_FN='mise() { if [ "$1" = shell ]; then eval "$(command mise "$@")"; else command mise "$@"; fi; }'

# java_probe FILE HEADER: writes a script that loads .aliases, runs java11 on its own line,
# then prints MISE_JAVA_VERSION. A file (not -c) lets aliases expand on later lines.
java_probe() {
	printf '%s\n%s\n. "%s/.aliases"\njava11\necho "$MISE_JAVA_VERSION"\n' \
		"$2" "$MISE_FN" "$REPO_DIR" >"$1"
}

test_java11_alias_sets_mise_variable_in_zsh() {
	stub mise 'echo "export MISE_JAVA_VERSION=temurin-11"'
	java_probe "$SANDBOX/java.zsh" "setopt aliases"
	assert_eq "$(zsh -f "$SANDBOX/java.zsh" 2>&1)" "temurin-11" "MISE_JAVA_VERSION after java11"
}

test_java11_alias_sets_mise_variable_in_bash() {
	stub mise 'echo "export MISE_JAVA_VERSION=temurin-11"'
	java_probe "$SANDBOX/java.sh" "shopt -s expand_aliases"
	assert_eq "$(bash "$SANDBOX/java.sh" 2>&1)" "temurin-11" "MISE_JAVA_VERSION after java11"
}

test_aliases_java11_is_plain_mise_shell_without_eval() {
	grep -qxF "alias java11='mise shell java@temurin-11'" "$REPO_DIR/.aliases" \
		|| _fail "java11 in .aliases must be: alias java11='mise shell java@temurin-11'"
}

test_fish_java11_is_plain_mise_shell_without_source() {
	grep -qxF "alias java11 'mise shell java@temurin-11'" "$REPO_DIR/.config/fish/alias.fish" \
		|| _fail "java11 in alias.fish must be: alias java11 'mise shell java@temurin-11'"
	assert_not_contains "$REPO_DIR/.config/fish/alias.fish" "| source"
}

# ---- R3: iterm2.py export drops per-session runtime keys --------------------

# export_arrangement: exports a "coding" arrangement whose one session holds runtime keys
# next to Bookmark and Columns; the defaults stub hands the fixture to iterm2.py.
export_arrangement() {
	export FIXTURE_PREFS="$SANDBOX/fixture.plist"
	python3 - "$FIXTURE_PREFS" <<'PY'
import plistlib
import sys

session = {
    "Bookmark": {"Name": "zsh"}, "Columns": 80,
    "Hosts": [{"Hostname": "example"}], "Directories": ["/tmp"],
    "Environment": {"PWD": "/tmp"}, "Commands": ["zsh"],
    "Hostname to Shell": {"host": "shell"}, "Name Controller State": {"state": 1},
    "Session GUID": "X", "Substitutions": {"a": "b"}, "Key Labels": {"k": "v"},
}
arrangement = {"Tabs": [{"Root": {"Subviews": [{"Session": session}]}}]}
with open(sys.argv[1], "wb") as handle:
    plistlib.dump({"Window Arrangements": {"coding": arrangement}}, handle)
PY
	stub defaults 'if [ "$1" = export ]; then cp "$FIXTURE_PREFS" "$3"; fi'
	python3 "$REPO_DIR/scripts/iterm2.py" export --file "$SANDBOX/exported.plist" >/dev/null
}

test_iterm2_export_strips_runtime_keys_from_arrangements() {
	export_arrangement
	local out
	out="$(python3 -c '
import plistlib
import sys

RUNTIME = {"Hosts", "Directories", "Environment", "Commands", "Hostname to Shell",
           "Name Controller State", "Session GUID", "Substitutions", "Key Labels"}

def keys(value):
    if isinstance(value, dict):
        for key, item in value.items():
            yield key
            yield from keys(item)
    elif isinstance(value, list):
        for item in value:
            yield from keys(item)

found = set(keys(plistlib.load(open(sys.argv[1], "rb"))))
print("runtime keys left: " + ", ".join(sorted(found & RUNTIME)))
sys.exit(1 if found & RUNTIME else 0)
' "$SANDBOX/exported.plist" 2>&1)" || _fail "$out"
}

# characterization: the export keeps Bookmark and Columns today.
test_iterm2_export_keeps_bookmark_and_columns() {
	export_arrangement
	python3 -c '
import plistlib
import sys

prefs = plistlib.load(open(sys.argv[1], "rb"))
session = prefs["Window Arrangements"]["coding"]["Tabs"][0]["Root"]["Subviews"][0]["Session"]
assert session["Bookmark"] == {"Name": "zsh"}, session
assert session["Columns"] == 80, session
' "$SANDBOX/exported.plist"
}

# machine_names: the identity names this Mac is known by; LocalHostName leaked before.
machine_names() {
	hostname -s
	if command -v scutil >/dev/null 2>&1; then
		scutil --get LocalHostName 2>/dev/null || true
		scutil --get ComputerName 2>/dev/null || true
	fi
}

# Hygiene: no machine identity name appears in a tracked product file (tests/ excluded).
test_no_tracked_file_contains_machine_identity_names() {
	local name hits
	while IFS= read -r name; do
		[ "${#name}" -ge 6 ] || continue
		hits="$(cd "$REPO_DIR" && git ls-files -z -- . ':!tests' | xargs -0 grep -lF -- "$name" || true)"
		assert_eq "$hits" "" "tracked files containing machine name [$name]"
	done < <(machine_names)
}

# ---- R4: the company logstash host is not tracked outside the local example -

test_company_logstash_host_is_not_tracked() {
	local hits
	hits="$(cd "$REPO_DIR" && git ls-files -z -- . ':!tests' | xargs -0 grep -lF -- 'cosng.net' \
		| grep -v 'fish-local\.example\.fish$' || true)"
	assert_eq "$hits" "" "tracked files containing cosng.net"
}

test_fish_local_example_file_holds_logstash_destination() {
	local example="$REPO_DIR/fish-local.example.fish"
	assert_file "$example"
	grep -Eq "LOGSTASH_DESTINATION[ =]" "$example" || _fail "no LOGSTASH_DESTINATION line in $example"
}

test_fish_config_sources_local_fish_file() {
	grep -Eq '(~|\$HOME)/\.config/fish/local\.fish' "$REPO_DIR/.config/fish/config.fish" \
		|| _fail "config.fish does not reference ~/.config/fish/local.fish"
}

# ---- R5: bootstrap reports failed steps and propagates tool failures -------

# stub_brew [BUNDLE_EXIT]: brew bundle records NONINTERACTIVE and exits BUNDLE_EXIT (default 0).
stub_brew() {
	export BUNDLE_EXIT="${1:-0}"
	stub brew 'if [ "$1" = bundle ]; then echo "$NONINTERACTIVE" >>"$SANDBOX/noninteractive"; exit "$BUNDLE_EXIT"; fi
exit 0'
}

# stub_git_clone: clone only creates the target directory; nothing touches the network.
stub_git_clone() {
	stub git 'if [ "$1" = clone ]; then for last; do :; done; mkdir -p "$last"; fi'
}

test_all_reports_failed_steps_and_still_runs_later_steps() {
	stub_brew 1
	stub_git_clone
	boot_without_host_mise all
	[ "$BOOT_RC" -ne 0 ] || _fail "bootstrap all should exit non-zero"
	assert_contains "$BOOT_OUT" "Failed steps:.*tools"
	assert_contains "$BOOT_OUT" "Failed steps:.*mise"
	assert_called "defaults write"
	assert_called "gh config set"
}

# mise is removed rather than hidden: hide_command would still make command -v succeed.
test_mise_step_fails_when_mise_is_missing() {
	boot_without_host_mise mise
	[ "$BOOT_RC" -ne 0 ] || _fail "bootstrap mise should exit non-zero without mise"
}

test_tools_step_runs_brew_bundle_noninteractively_with_yes() {
	stub_brew 0
	boot tools
	assert_file "$SANDBOX/noninteractive"
	assert_eq "$(cat "$SANDBOX/noninteractive")" "1" "NONINTERACTIVE seen by brew bundle"
}

# ---- R6: readme quick start -------------------------------------------------

test_readme_clones_over_https_before_bootstrap() {
	assert_contains "$REPO_DIR/readme.md" "https://github.com/Thurmann/dotfiles.git"
}

test_readme_switches_origin_to_ssh_after_bootstrap() {
	assert_contains "$REPO_DIR/readme.md" \
		"git remote set-url origin git@github.com:Thurmann/dotfiles.git"
}

# ---- R7: iterm2 import backs up the current prefs first --------------------

test_iterm2_import_backs_up_current_prefs_before_import() {
	export FIXTURE_PREFS="$SANDBOX/current.plist"
	python3 -c 'import plistlib, sys; plistlib.dump({"PromptOnQuit": True}, open(sys.argv[1], "wb"))' \
		"$FIXTURE_PREFS"
	stub pgrep 'exit 1'
	stub defaults 'if [ "$1" = export ]; then cp "$FIXTURE_PREFS" "$3"; fi'
	python3 "$REPO_DIR/scripts/iterm2.py" import >"$SANDBOX/import.out" 2>&1
	local bak
	bak="$(ls "$HOME"/Library/Preferences/com.googlecode.iterm2.*.bak.plist 2>/dev/null | head -1)"
	[ -n "$bak" ] || _fail "no com.googlecode.iterm2.*.bak.plist under $HOME/Library/Preferences"
	assert_before "defaults export com.googlecode.iterm2 $bak" "defaults import"
}

# ---- R8: .zshrc works without oh-my-zsh and runs compinit after it -----------

test_zshrc_interactive_start_without_oh_my_zsh_has_no_missing_file_error() {
	ln -s "$REPO_DIR/.zshrc" "$HOME/.zshrc"
	local out
	out="$(zsh -i -c exit 2>&1 || true)"
	if printf '%s\n' "$out" | grep -q "no such file"; then
		_fail "zsh -i reported a missing file: $out"
	fi
}

test_zshrc_has_no_compinit_before_oh_my_zsh_is_sourced() {
	local src first
	src="$(grep -n 'oh-my-zsh\.sh' "$REPO_DIR/.zshrc" | grep -v ':[[:space:]]*#' | head -1 | cut -d: -f1)"
	first="$(grep -n 'compinit' "$REPO_DIR/.zshrc" | grep -v ':[[:space:]]*#' | head -1 | cut -d: -f1)"
	[ -n "$src" ] || _fail "no line sources oh-my-zsh.sh"
	[ -z "$first" ] || [ "$first" -gt "$src" ] \
		|| _fail "compinit (line $first) runs before oh-my-zsh.sh (line $src)"
}

# ---- R9: intellij without an IDE config dir fails and names Toolbox ----------

test_intellij_install_without_ide_exits_3_and_mentions_toolbox() {
	mkdir -p "$SANDBOX/jb"
	JETBRAINS_CONFIG_ROOT="$SANDBOX/jb" run_script "$REPO_DIR/scripts/intellij.sh" install
	assert_eq "$SCRIPT_RC" 3 "intellij.sh exit"
	assert_contains "$SCRIPT_OUT" "Toolbox"
}

test_bootstrap_intellij_fails_without_ide_config_dir() {
	mkdir -p "$SANDBOX/jb"
	export JETBRAINS_CONFIG_ROOT="$SANDBOX/jb"
	boot intellij
	[ "$BOOT_RC" -ne 0 ] || _fail "bootstrap intellij should exit non-zero"
}

# ---- R10: the login shell comes from dscl, not $SHELL -----------------------

# stub_shell_env DSCL_SHELL: dscl reports DSCL_SHELL; brew --prefix points at a fake zsh.
stub_shell_env() {
	export DSCL_SHELL="$1" FAKE_PREFIX="$SANDBOX/prefix" SHELL=/bin/bash
	mkdir -p "$FAKE_PREFIX/bin"
	printf '#!/usr/bin/env bash\n' >"$FAKE_PREFIX/bin/zsh"
	chmod +x "$FAKE_PREFIX/bin/zsh"
	stub brew 'if [ "$1" = --prefix ]; then echo "$FAKE_PREFIX"; fi'
	stub dscl 'echo "UserShell: $DSCL_SHELL"'
	stub_git_clone
}

test_shell_step_keeps_login_shell_reported_by_dscl() {
	stub_shell_env "$SANDBOX/prefix/bin/zsh"
	boot shell
	assert_eq "$BOOT_RC" 0 "bootstrap shell exit"
	assert_not_called "chsh"
}

# characterization: chsh runs today because $SHELL differs from zsh.
test_shell_step_changes_shell_when_dscl_reports_bash() {
	stub_shell_env /bin/bash
	boot shell
	assert_called "chsh -s $SANDBOX/prefix/bin/zsh"
}

# ---- R11: fish config uses fish_add_path and guards starship ----------------

FISH_CONFIG="$REPO_DIR/.config/fish/config.fish"

test_fish_config_prepends_homebrew_with_fish_add_path() {
	assert_contains "$FISH_CONFIG" "fish_add_path"
}

test_fish_config_does_not_reset_path_to_system_dirs() {
	assert_not_contains "$FISH_CONFIG" "set PATH /usr/local/bin /usr/bin"
}

test_fish_config_guards_starship_with_type_check() {
	assert_contains "$FISH_CONFIG" "type -q starship"
}

# characterization: config.fish already parses.
test_fish_config_parses() {
	fish -n "$FISH_CONFIG" || _fail "fish -n rejected config.fish"
}

run_tests
