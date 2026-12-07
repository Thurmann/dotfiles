#!/usr/bin/env bash
# Sets up GitHub over SSH and clones every non-archived repo of the logged-in
# user into $WORKSPACE. Safe to re-run: an existing key or directory is kept.
set -euo pipefail

WORKSPACE="${WORKSPACE:-$HOME/workspace}"
KEY="$HOME/.ssh/githubkey"
HOST_NAME="$(hostname -s)"

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

ensure_gh_login() {
    if ! gh auth status >/dev/null 2>&1; then
        gh auth login --hostname github.com --git-protocol ssh --web --skip-ssh-key \
            --scopes admin:public_key
        return 0
    fi
    ensure_public_key_scope
}

# A login made before the key upload existed lacks admin:public_key, so the upload would fail.
ensure_public_key_scope() {
    local status
    status="$(gh auth status 2>&1 || true)"
    if [[ "$status" == *admin:public_key* ]]; then
        return 0
    fi
    gh auth refresh -h github.com -s admin:public_key
}

set_git_protocol_ssh() {
    # Set both the global default and the github.com override: an old
    # per-host https setting would otherwise win for github.com.
    gh config set git_protocol ssh
    gh config set -h github.com git_protocol ssh
}

ensure_key() {
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    if [[ -f "$KEY" ]]; then
        printf 'skip key %s\n' "$KEY"
        return 0
    fi
    ssh-keygen -t ed25519 -f "$KEY" -N "" -C "$(whoami)@$HOST_NAME github"
}

upload_key() {
    local body keys
    body="$(awk '{print $2}' "$KEY.pub")"
    # Read the whole listing first: piping into grep -q under pipefail can fail
    # gh with SIGPIPE. A failed listing falls through to the add attempt.
    keys="$(gh ssh-key list)" || keys=""
    # Compare the key body, not the whole line, so the comment does not matter.
    if grep -qF -- "$body" <<<"$keys"; then
        return 0
    fi
    if ! gh ssh-key add "$KEY.pub" --title "$HOST_NAME"; then
        die "could not add the SSH key; run: gh auth refresh -h github.com -s admin:public_key"
    fi
}

clone_repos() {
    local repos name url failures=0
    mkdir -p "$WORKSPACE"
    repos="$(gh repo list --limit 1000 --no-archived --json name,sshUrl \
        --jq '.[] | "\(.name)\t\(.sshUrl)"')"
    while IFS=$'\t' read -r name url; do
        [[ -n "$name" ]] || continue
        if [[ -e "$WORKSPACE/$name" ]]; then
            printf 'skip %s\n' "$name"
        elif git clone "$url" "$WORKSPACE/$name"; then
            printf 'cloned %s\n' "$name"
        else
            printf 'failed %s\n' "$name" >&2
            failures=$((failures + 1))
        fi
    done <<<"$repos"
    if ((failures > 0)); then
        printf 'error: %s clone(s) failed\n' "$failures" >&2
        return 1
    fi
}

main() {
    command -v gh >/dev/null || die "gh is not installed; run bootstrap.sh tools first"
    ensure_gh_login
    set_git_protocol_ssh
    ensure_key
    upload_key
    clone_repos
}

main
