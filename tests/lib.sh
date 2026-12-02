#!/usr/bin/env bash
# Shared helpers for the dotfiles tests. Each test file sources this file,
# defines test_* functions, and ends with `run_tests`.
#
# Every test runs in a fresh sandbox: a temporary HOME and a stub bin
# directory first on PATH, so nothing touches the real machine or network.

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_DIR
REAL_PATH="$PATH"

# Creates the sandbox and exports SANDBOX, HOME, STUB_BIN and CALLS_LOG.
# Commands with side effects are stubbed by default; each stub records its
# arguments as one line "<name> <args...>" in $CALLS_LOG and exits 0.
make_sandbox() {
	SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-test.XXXXXX")"
	SANDBOX="$(cd "$SANDBOX" && pwd -P)"
	export SANDBOX
	export HOME="$SANDBOX/home"
	export STUB_BIN="$SANDBOX/bin"
	export CALLS_LOG="$SANDBOX/calls.log"
	mkdir -p "$HOME" "$STUB_BIN"
	: >"$CALLS_LOG"
	export PATH="$STUB_BIN:$REAL_PATH"
	unset ZSH_CUSTOM GIT_USER_NAME GIT_USER_EMAIL JETBRAINS_CONFIG_ROOT WORKSPACE
	local name
	for name in brew gh ssh-keygen defaults killall chsh sudo curl mise idea \
		pgrep osascript open docker; do
		stub "$name"
	done
}

remove_sandbox() {
	[ -n "${SANDBOX:-}" ] && rm -rf "$SANDBOX"
	export PATH="$REAL_PATH"
}

# stub NAME [BODY]: installs $STUB_BIN/NAME. It logs "NAME args..." to
# $CALLS_LOG and then runs BODY (bash code, "$@" available), if given.
stub() {
	local name="$1" body="${2:-}"
	cat >"$STUB_BIN/$name" <<STUB
#!/usr/bin/env bash
echo "$name \$*" >>"\$CALLS_LOG"
$body
STUB
	chmod +x "$STUB_BIN/$name"
}

# Removes a default stub so the real command (if any) is used, or none.
unstub() {
	rm -f "$STUB_BIN/$1"
}

# Makes a command look absent even if it exists on the real PATH.
hide_command() {
	printf '#!/usr/bin/env bash\nexit 127\n' >"$STUB_BIN/$1"
}

called() {
	grep -q -- "$1" "$CALLS_LOG"
}

# Exits the test's subshell so later assertions cannot mask a failure.
_fail() {
	echo "  assertion failed: $*" >&2
	exit 1
}

assert_eq() {
	[ "$1" = "$2" ] || _fail "expected [$2] got [$1] ${3:-}"
}

assert_link() {
	[ -L "$1" ] || _fail "$1 is not a symlink"
	[ "$(readlink "$1")" = "$2" ] || _fail "$1 -> $(readlink "$1"), expected $2"
}

assert_file() {
	[ -f "$1" ] || _fail "missing file $1"
}

assert_no_file() {
	[ ! -e "$1" ] || _fail "unexpected $1"
}

assert_contains() {
	grep -q -- "$2" "$1" || _fail "$1 does not contain [$2]"
}

assert_not_contains() {
	! grep -q -- "$2" "$1" || _fail "$1 contains [$2]"
}

assert_called() {
	called "$1" || _fail "expected call matching [$1]; calls: $(tr '\n' ';' <"$CALLS_LOG")"
}

assert_not_called() {
	! called "$1" || _fail "unexpected call matching [$1]"
}

# Runs every test_* function in a fresh sandbox and prints PASS/FAIL lines.
run_tests() {
	local test_name failed=0
	for test_name in $(declare -F | awk '{print $3}' | grep '^test_'); do
		make_sandbox
		# Not run as an if-condition: that would disable set -e in the subshell.
		(set -e; cd "$SANDBOX"; "$test_name") >"$SANDBOX/out.log" 2>&1
		if [ "$?" -eq 0 ]; then
			echo "PASS $test_name"
		else
			echo "FAIL $test_name"
			sed 's/^/    /' "$SANDBOX/out.log" | tail -20
			failed=1
		fi
		remove_sandbox
	done
	return "$failed"
}
