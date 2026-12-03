#!/usr/bin/env bash
# Specifies scripts/intellij_mise_jdks.py. The IntelliJ config is a fixture in
# the sandbox; mise and pgrep are stubs from lib.sh. The real config is never read.
. "$(dirname "$0")/lib.sh"

SCRIPT="$REPO_DIR/scripts/intellij_mise_jdks.py"

# options_dir VERSION / table_of VERSION: the IntelliJ config folder and its jdk.table.xml in the sandbox.
options_dir() {
	echo "$SANDBOX/jb/IntelliJIdea$1/options"
}

table_of() {
	echo "$(options_dir "$1")/jdk.table.xml"
}

# jdk_block NAME VERSION HOME: a JavaSDK block whose roots point at HOME, as IntelliJ writes them.
jdk_block() {
	cat <<XML
    <jdk version="2">
      <name value="$1" />
      <type value="JavaSDK" />
      <version value="$2" />
      <homePath value="$3" />
      <roots>
        <annotationsPath>
          <root type="composite">
            <root url="jar://\$APPLICATION_HOME_DIR\$/plugins/java/lib/resources/jdkAnnotations.jar!/" type="simple" />
          </root>
        </annotationsPath>
        <classPath>
          <root type="composite">
            <root url="jrt://$3!/java.base" type="simple" />
            <root url="jrt://$3!/java.sql" type="simple" />
          </root>
        </classPath>
        <sourcePath>
          <root type="composite">
            <root url="jar://$3/lib/src.zip!/java.base" type="simple" />
          </root>
        </sourcePath>
      </roots>
      <additional />
    </jdk>
XML
}

kotlin_block() {
	cat <<'XML'
    <jdk version="2">
      <name value="Kotlin SDK" />
      <type value="KotlinSDK" />
      <homePath value="" />
      <roots>
        <annotationsPath>
          <root type="composite">
            <root url="jar://$APPLICATION_HOME_DIR$/plugins/Kotlin/kotlinc/lib/kotlin-stdlib.jar!/" type="simple" />
          </root>
        </annotationsPath>
      </roots>
      <additional />
    </jdk>
XML
}

# write_fixture VERSION: a jdk.table.xml modelled on the real IntelliJ 2026.3 file.
write_fixture() {
	local file
	file="$(table_of "$1")"
	mkdir -p "$(dirname "$file")"
	{
		echo '<application>'
		echo '  <component name="ProjectJdkTable">'
		jdk_block 21 'Eclipse Temurin version 21.0.2' '$USER_HOME$/.sdkman/candidates/java/21.0.2-tem'
		jdk_block temurin-21 'Eclipse Temurin 21.0.2 - aarch64' '$USER_HOME$/.sdkman/candidates/java/current'
		jdk_block 17 'java version &quot;17.0.10&quot;' '/Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home'
		jdk_block 25 'java version &quot;25.0.5&quot;' '$USER_HOME$/.sdkman/candidates/java/25.0.5.1+2-tem'
		jdk_block 8 '1.8.0_392' '$USER_HOME$/.sdkman/candidates/java/8.0.392-tem'
		kotlin_block
		echo '  </component>'
		echo '</application>'
	} >"$file"
}

# pre_install MAJOR: a mise-installed Temurin JDK, as mise would have left it.
pre_install() {
	local dir="$HOME/.local/share/mise/installs/java/temurin-$1.0.9"
	mkdir -p "$dir"
	echo "JAVA_VERSION=\"$1.0.9\"" >"$dir/release"
}

# setup_jdks: fixture in the 2026.3 config, mise installs for 17 and 21, IntelliJ not running.
# The mise stub answers "where" from the installs dir and "install" creates it, failing for MISE_FAIL_INSTALL.
setup_jdks() {
	write_fixture 2026.3
	pre_install 17
	pre_install 21
	stub pgrep 'exit 1'
	stub mise '
major="${2#java@temurin-}"
dir="$HOME/.local/share/mise/installs/java/temurin-$major.0.9"
case "$1" in
where)
	[ -d "$dir" ] || exit 1
	echo "$dir"
	;;
install)
	[ "${MISE_FAIL_INSTALL:-}" != "$major" ] || exit 1
	mkdir -p "$dir"
	echo "JAVA_VERSION=\"$major.0.9\"" >"$dir/release"
	;;
esac'
}

# run_jdks ARGS: runs the script against the sandbox config root; sets JDK_STATUS and JDK_OUT.
run_jdks() {
	assert_file "$SCRIPT"
	set +e
	JETBRAINS_CONFIG_ROOT="$SANDBOX/jb" python3 "$SCRIPT" "$@" >"$SANDBOX/jdks.out" 2>&1
	JDK_STATUS=$?
	set -e
	JDK_OUT="$(cat "$SANDBOX/jdks.out")"
}

# block_of FILE NAME: the text of the <jdk> block whose name is NAME (empty if none).
block_of() {
	awk -v name="$2" '
		/<jdk / { buf = ""; on = 1 }
		on { buf = buf $0 "\n" }
		on && /<\/jdk>/ {
			if (index(buf, "<name value=\"" name "\" />") > 0) printf "%s", buf
			on = 0
		}
	' "$1"
}

# out_has LINE_REGEX: the script output has a line matching the extended regex.
out_has() {
	printf '%s\n' "$JDK_OUT" | grep -qE -- "$1" || _fail "output has no line matching [$1]: $JDK_OUT"
}

count_backups() {
	ls "$(options_dir 2026.3)"/jdk.table.xml.*.bak 2>/dev/null | wc -l | tr -d ' '
}

# assert_repointed FILE NAME MAJOR: the JavaSDK block NAME uses the mise home for MAJOR everywhere.
assert_repointed() {
	local block home urls
	home="\$USER_HOME\$/.local/share/mise/installs/java/temurin-$3.0.9"
	block="$(block_of "$1" "$2")"
	[ -n "$block" ] || _fail "no JavaSDK block named $2"
	printf '%s\n' "$block" | grep -qF "<homePath value=\"$home\" />" || _fail "$2: homePath not repointed"
	printf '%s\n' "$block" | grep -qF "<version value=\"Eclipse Temurin version $3.0.9\" />" \
		|| _fail "$2: version not updated"
	urls="$(printf '%s\n' "$block" | grep -F 'url="' | grep -v APPLICATION_HOME_DIR || true)"
	[ -n "$urls" ] || _fail "$2: no roots"
	assert_eq "$(printf '%s\n' "$urls" | grep -cF "$home")" "$(printf '%s\n' "$urls" | wc -l | tr -d ' ')" \
		"$2: a root url was not repointed"
	! printf '%s\n' "$block" | grep -qE 'sdkman|/Library/' || _fail "$2: old home left behind"
	assert_contains "$1" '<root url="jar://$APPLICATION_HOME_DIR$/plugins/java/lib/resources/jdkAnnotations.jar!/"'
}

# ---- scripts/intellij_mise_jdks.py ------------------------------------------

test_repoints_java_sdks_to_mise() {
	setup_jdks
	local f
	f="$(table_of 2026.3)"
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	assert_repointed "$f" 21 21
	assert_repointed "$f" temurin-21 21
	assert_repointed "$f" 17 17
	assert_contains "$f" '<name value="temurin-21" />'
	assert_contains "$f" '<name value="25" />'
	assert_contains "$f" '<name value="8" />'
}

test_installs_missing_jdk_and_repoints_it() {
	setup_jdks
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	assert_called "mise install java@temurin-25"
	assert_repointed "$(table_of 2026.3)" 25 25
}

test_no_install_leaves_missing_jdk_unchanged() {
	setup_jdks
	local f
	f="$(table_of 2026.3)"
	cp "$f" "$SANDBOX/before.xml"
	run_jdks --no-install
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	assert_not_called "mise install"
	assert_eq "$(block_of "$f" 25)" "$(block_of "$SANDBOX/before.xml" 25)" "block 25 changed"
	out_has '^25: skipped'
}

test_failed_install_leaves_jdk_unchanged_and_reports_it() {
	setup_jdks
	local f
	f="$(table_of 2026.3)"
	cp "$f" "$SANDBOX/before.xml"
	export MISE_FAIL_INSTALL=8
	run_jdks
	unset MISE_FAIL_INSTALL
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	assert_called "mise install java@temurin-8"
	assert_eq "$(block_of "$f" 8)" "$(block_of "$SANDBOX/before.xml" 8)" "block 8 changed"
	out_has '^8: skipped'
}

test_kotlin_sdk_block_is_untouched() {
	setup_jdks
	local f before after
	f="$(table_of 2026.3)"
	before="$(block_of "$f" 'Kotlin SDK')"
	[ -n "$before" ] || _fail "fixture has no Kotlin SDK block"
	run_jdks
	after="$(block_of "$f" 'Kotlin SDK')"
	assert_eq "$after" "$before" "Kotlin SDK block changed"
}

test_backup_is_written_before_rewrite() {
	setup_jdks
	local f baks
	f="$(table_of 2026.3)"
	cp "$f" "$SANDBOX/before.xml"
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	assert_eq "$(count_backups)" 1 "expected one backup"
	baks="$(ls "$(options_dir 2026.3)"/jdk.table.xml.*.bak)"
	cmp -s "$baks" "$SANDBOX/before.xml" || _fail "backup differs from the original"
	printf '%s\n' "$JDK_OUT" | grep -qF -- "$baks" || _fail "output does not print the backup path"
}

test_dry_run_writes_nothing() {
	setup_jdks
	local f
	f="$(table_of 2026.3)"
	cp "$f" "$SANDBOX/before.xml"
	run_jdks --dry-run
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	cmp -s "$f" "$SANDBOX/before.xml" || _fail "dry-run changed jdk.table.xml"
	assert_eq "$(count_backups)" 0 "dry-run made a backup"
	assert_not_called "mise install"
	out_has '^21: .* -> .*temurin-21\.0\.9'
}

test_refuses_while_intellij_runs() {
	setup_jdks
	local f
	f="$(table_of 2026.3)"
	cp "$f" "$SANDBOX/before.xml"
	stub pgrep 'exit 0'
	run_jdks
	assert_eq "$JDK_STATUS" 2 "$JDK_OUT"
	assert_called "pgrep -f IntelliJ IDEA"
	printf '%s\n' "$JDK_OUT" \
		| grep -qF "Quit IntelliJ IDEA first (it overwrites jdk.table.xml when it exits), or pass --force" \
		|| _fail "missing quit message: $JDK_OUT"
	cmp -s "$f" "$SANDBOX/before.xml" || _fail "jdk.table.xml changed while IntelliJ runs"
}

test_force_proceeds_while_intellij_runs() {
	setup_jdks
	stub pgrep 'exit 0'
	run_jdks --force
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	assert_repointed "$(table_of 2026.3)" 21 21
}

test_second_run_changes_nothing() {
	setup_jdks
	local f
	f="$(table_of 2026.3)"
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	cp "$f" "$SANDBOX/after1.xml"
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	cmp -s "$f" "$SANDBOX/after1.xml" || _fail "second run changed jdk.table.xml"
	assert_eq "$(count_backups)" 1 "second run made another backup"
	out_has '^21: already on mise$'
	out_has '^temurin-21: already on mise$'
	out_has '^17: already on mise$'
	out_has '^25: already on mise$'
}

test_picks_newest_config_dir() {
	setup_jdks
	write_fixture 2025.3
	write_fixture 2025.10
	cp "$(table_of 2025.3)" "$SANDBOX/before-2025-3.xml"
	cp "$(table_of 2025.10)" "$SANDBOX/before-2025-10.xml"
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	assert_repointed "$(table_of 2026.3)" 21 21
	cmp -s "$(table_of 2025.3)" "$SANDBOX/before-2025-3.xml" || _fail "2025.3 config was changed"
	cmp -s "$(table_of 2025.10)" "$SANDBOX/before-2025-10.xml" || _fail "2025.10 config was changed"
}

test_version_sort_picks_2025_10_over_2025_3() {
	setup_jdks
	write_fixture 2025.3
	write_fixture 2025.10
	rm -rf "$SANDBOX/jb/IntelliJIdea2026.3"
	cp "$(table_of 2025.3)" "$SANDBOX/before-2025-3.xml"
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	assert_repointed "$(table_of 2025.10)" 21 21
	cmp -s "$(table_of 2025.3)" "$SANDBOX/before-2025-3.xml" || _fail "2025.3 config was changed"
}

test_no_config_dir_exits_1() {
	setup_jdks
	rm -rf "$SANDBOX/jb/IntelliJIdea2026.3"
	run_jdks
	assert_eq "$JDK_STATUS" 1 "$JDK_OUT"
	printf '%s\n' "$JDK_OUT" | grep -qi 'intellij' || _fail "no message about IntelliJ: $JDK_OUT"
}

test_skips_java_sdk_without_version_or_major() {
	setup_jdks
	local f
	f="$(table_of 2026.3)"
	mkdir -p "$(dirname "$f")"
	cat >"$f" <<'XML'
<application>
  <component name="ProjectJdkTable">
    <jdk version="2">
      <name value="dev" />
      <type value="JavaSDK" />
      <homePath value="$USER_HOME$/.sdkman/candidates/java/current" />
      <roots>
      </roots>
      <additional />
    </jdk>
  </component>
</application>
XML
	cp "$f" "$SANDBOX/before.xml"
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	cmp -s "$f" "$SANDBOX/before.xml" || _fail "file with an unknown-version SDK was changed"
	out_has '^dev: skipped'
	assert_eq "$(count_backups)" 0 "no change should mean no backup"
}

test_rewrites_every_jdk_root_and_drops_duplicates() {
	setup_jdks
	local f block mise_home count
	f="$(table_of 2026.3)"
	# Like the real file: homePath is on sdkman, but stale roots still point at an old /Library JDK.
	cat <<'XML' | sed "s|@LIB@|/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home|g" >"$f"
<application>
  <component name="ProjectJdkTable">
    <jdk version="2">
      <name value="21" />
      <type value="JavaSDK" />
      <version value="Eclipse Temurin version 21.0.2" />
      <homePath value="$USER_HOME$/.sdkman/candidates/java/21.0.2-tem" />
      <roots>
        <annotationsPath>
          <root type="composite">
            <root url="jar://$APPLICATION_HOME_DIR$/plugins/java/lib/resources/jdkAnnotations.jar!/" type="simple" />
          </root>
        </annotationsPath>
        <classPath>
          <root type="composite">
            <root url="jrt://$USER_HOME$/.sdkman/candidates/java/21.0.2-tem!/java.base" type="simple" />
            <root url="jrt://@LIB@!/java.base" type="simple" />
            <root url="jrt://@LIB@!/java.sql" type="simple" />
            <root url="jrt://@LIB@!/java.sql" type="simple" />
          </root>
        </classPath>
        <sourcePath>
          <root type="composite">
            <root url="jar://@LIB@/lib/src.zip!/java.base" type="simple" />
            <root url="jar://$USER_HOME$/.sdkman/candidates/java/21.0.2-tem/lib/src.zip!/java.base" type="simple" />
          </root>
        </sourcePath>
      </roots>
      <additional />
    </jdk>
  </component>
</application>
XML
	run_jdks
	assert_eq "$JDK_STATUS" 0 "$JDK_OUT"
	block="$(block_of "$f" 21)"
	mise_home='$USER_HOME$/.local/share/mise/installs/java/temurin-21.0.9'
	! printf '%s\n' "$block" | grep -qE 'sdkman|/Library/' || _fail "old JDK path left in block 21"
	count="$(printf '%s\n' "$block" | grep -cF "jrt://$mise_home!/java.base")"
	assert_eq "$count" 1 "java.base jrt root count"
	count="$(printf '%s\n' "$block" | grep -cF "jrt://$mise_home!/java.sql")"
	assert_eq "$count" 1 "java.sql jrt root count"
	count="$(printf '%s\n' "$block" | grep -cF "jar://$mise_home/lib/src.zip!/java.base")"
	assert_eq "$count" 1 "src.zip root count"
	assert_contains "$f" '<root url="jar://$APPLICATION_HOME_DIR$/plugins/java/lib/resources/jdkAnnotations.jar!/"'
}

run_tests
