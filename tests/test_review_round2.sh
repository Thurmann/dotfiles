#!/usr/bin/env bash
# Specifies review round 2 (R12): bootstrap tools with -y and no Homebrew asks for sudo up front,
# keeps the sudo timestamp fresh while brew-install.sh runs, and stops when sudo fails.
# shellcheck source=lib.sh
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

# setup_repo: copies the checkout and replaces its brew-install.sh with a logging stub.
# The stub also records how many bootstrap processes of this sandbox are alive while it runs
# (the main one plus a sudo keepalive loop, if one was started) into $SANDBOX/during.count.
setup_repo() {
	cp -R "$REPO_DIR" "$SANDBOX/repo"
	cat >"$SANDBOX/repo/brew-install.sh" <<'EOF'
#!/usr/bin/env bash
echo "brew-install" >>"$CALLS_LOG"
ps -axo command | grep -F "$SANDBOX" | grep -v grep | grep -c bootstrap.sh >"$SANDBOX/during.count" || true
EOF
}

# run_fresh ARGS: runs the copied bootstrap.sh with ARGS and stdin closed. Brew is off PATH
# and BREW_CANDIDATES points nowhere, so load_brew_env cannot find a real Homebrew.
# Sets BOOT_RC and BOOT_OUT.
run_fresh() {
	BOOT_OUT="$SANDBOX/boot.out"
	BOOT_RC=0
	env PATH="$STUB_BIN:/usr/bin:/bin:/usr/sbin:/sbin" BREW_CANDIDATES=/nonexistent \
		bash "$SANDBOX/repo/bootstrap.sh" "$@" </dev/null >"$BOOT_OUT" 2>&1 || BOOT_RC=$?
}

# sandbox_processes: command lines of live processes that mention this sandbox.
sandbox_processes() {
	# shellcheck disable=SC2009 # ps is the only way to see command lines here
	ps -axo command | grep -F "$SANDBOX" | grep -v grep || true
}

test_yes_tools_without_brew_runs_sudo_v_before_brew_install() {
	setup_repo
	unstub brew
	run_fresh -y tools
	assert_eq "$BOOT_RC" 0 "bootstrap exit"
	assert_before "sudo -v" "brew-install"
}

test_yes_tools_with_brew_present_skips_sudo_v() {
	setup_repo
	run_fresh -y tools
	assert_eq "$BOOT_RC" 0 "bootstrap exit"
	assert_called "brew-install"
	assert_not_called "sudo -v"
}

test_tools_without_yes_and_without_brew_skips_sudo_v() {
	setup_repo
	unstub brew
	run_fresh tools
	assert_not_called "sudo -v"
}

test_yes_tools_stops_when_sudo_v_fails() {
	setup_repo
	unstub brew
	# shellcheck disable=SC2016 # the stub body expands $1 when it runs
	stub sudo 'if [ "$1" = -v ]; then exit 1; fi'
	run_fresh -y tools
	[ "$BOOT_RC" -ne 0 ] || _fail "bootstrap must exit non-zero when sudo -v fails"
	assert_not_called "brew-install"
}

test_sudo_keepalive_is_running_during_brew_install_and_gone_after_exit() {
	setup_repo
	unstub brew
	run_fresh -y tools
	# Main bootstrap process plus the keepalive loop (a subshell with the same command line).
	local during
	during="$(cat "$SANDBOX/during.count" 2>/dev/null || echo 0)"
	[ "$during" -ge 2 ] || _fail "expected a sudo keepalive alongside bootstrap during brew-install, saw $during"
	sleep 1
	local left
	left="$(sandbox_processes)"
	if [ -n "$left" ]; then
		# shellcheck disable=SC2009 # same ps lookup as sandbox_processes
		ps -axo pid=,command= | grep -F "$SANDBOX" | grep -v grep | awk '{print $1}' | xargs kill 2>/dev/null || true
		_fail "keepalive still running after bootstrap exit: $left"
	fi
}

run_tests
