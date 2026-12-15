#!/usr/bin/env bash
# The shared agent rules live in .config/agents/AGENTS.md and reach Codex
# (~/.codex/AGENTS.md) and Claude Code (~/.claude/CLAUDE.md imports them).
. "$(dirname "$0")/lib.sh"

RULES=".config/agents/AGENTS.md"

boot_symlink() {
	bash "$REPO_DIR/bootstrap.sh" -y symlink </dev/null >"$SANDBOX/boot.out" 2>&1 \
		|| _fail "bootstrap symlink failed: $(tail -5 "$SANDBOX/boot.out")"
}

test_rules_forbid_committing_to_default_branch() {
	assert_contains "$REPO_DIR/$RULES" 'Never commit directly to the default branch'
}

test_rules_forbid_rewriting_default_branch_history() {
	assert_contains "$REPO_DIR/$RULES" "Never change the default branch's history"
}

test_rules_allow_almost_everything_on_own_branches() {
	assert_contains "$REPO_DIR/$RULES" 'On your own branches almost everything is allowed'
}

test_symlink_links_shared_rules() {
	boot_symlink
	assert_link "$HOME/$RULES" "$REPO_DIR/$RULES"
}

test_symlink_links_codex_rules() {
	boot_symlink
	assert_link "$HOME/.codex/AGENTS.md" "$REPO_DIR/$RULES"
}

test_symlink_links_claude_md_that_imports_shared_rules() {
	boot_symlink
	assert_link "$HOME/.claude/CLAUDE.md" "$REPO_DIR/claude/CLAUDE.md"
	assert_contains "$HOME/.claude/CLAUDE.md" '^@~/.config/agents/AGENTS.md$'
}

test_symlink_backs_up_existing_claude_md() {
	mkdir -p "$HOME/.claude"
	echo old >"$HOME/.claude/CLAUDE.md"
	boot_symlink
	ls "$HOME/.claude"/CLAUDE.md.*.bak >/dev/null 2>&1 || _fail "existing CLAUDE.md was not backed up"
}

run_tests
