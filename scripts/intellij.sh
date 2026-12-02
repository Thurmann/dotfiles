#!/usr/bin/env bash
# Install or export the IntelliJ IDEA settings tracked under intellij/config.
# Usage: intellij.sh install|export
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="$REPO/intellij/config"
PLUGINS_FILE="$REPO/intellij/plugins.txt"
JB_ROOT="${JETBRAINS_CONFIG_ROOT:-$HOME/Library/Application Support/JetBrains}"

usage() {
  echo "usage: $(basename "$0") install|export" >&2
}

# Newest IntelliJIdea* config directory. Globs and sort -V keep paths with spaces intact.
find_ide_dir() {
  local dir
  local found=()
  for dir in "$JB_ROOT"/IntelliJIdea*/; do
    if [[ -d "$dir" ]]; then
      found+=("${dir%/}")
    fi
  done
  if [[ ${#found[@]} -eq 0 ]]; then
    return 0
  fi
  printf '%s\n' "${found[@]}" | sort -V | tail -n 1
}

# Copy every tracked file into the IDE directory. A differing existing file is kept as a
# timestamped .bak so a settings change made in the IDE is never silently lost.
copy_config() {
  local target="$1"
  local stamp src rel dest
  stamp="$(date +%Y%m%d%H%M%S)"
  while IFS= read -r -d '' src; do
    rel="${src#"$SRC_DIR"/}"
    dest="$target/$rel"
    mkdir -p "$(dirname "$dest")"
    if [[ -e "$dest" ]] && ! cmp -s "$src" "$dest"; then
      mv "$dest" "$dest.$stamp.bak"
      echo "backed up $rel to $rel.$stamp.bak"
    fi
    cp "$src" "$dest"
    echo "installed $rel"
  done < <(find "$SRC_DIR" -type f -print0)
}

# Copy the live IDE files back over the tracked copies; files the IDE does not have are skipped.
export_config() {
  local target="$1"
  local src rel from
  while IFS= read -r -d '' src; do
    rel="${src#"$SRC_DIR"/}"
    from="$target/$rel"
    if [[ -f "$from" ]]; then
      cp "$from" "$src"
      echo "exported $rel"
    else
      echo "skipped $rel (missing in $target)"
    fi
  done < <(find "$SRC_DIR" -type f -print0)
}

print_manual_hint() {
  echo "Install JetBrains Toolbox and enable shell scripts, or install these plugins from Settings > Plugins:"
  printf '  %s\n' "$@"
}

# A missing or failing idea launcher is not fatal: the ids are printed for manual install.
install_plugins() {
  local line rc=0
  local ids=()
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line//[[:space:]]/}"
    if [[ -n "$line" && "$line" != \#* ]]; then
      ids+=("$line")
    fi
  done < "$PLUGINS_FILE"
  if [[ ${#ids[@]} -eq 0 ]]; then
    return 0
  fi
  if ! command -v idea >/dev/null 2>&1; then
    echo "idea command not found."
    print_manual_hint "${ids[@]}"
    return 0
  fi
  idea installPlugins "${ids[@]}" || rc=$?
  if [[ $rc -ne 0 ]]; then
    echo "warning: idea installPlugins failed (exit $rc)."
    print_manual_hint "${ids[@]}"
  fi
}

main() {
  if [[ $# -ne 1 ]]; then
    usage
    exit 1
  fi
  case "$1" in
    install | export) ;;
    *)
      usage
      exit 1
      ;;
  esac

  local target
  target="$(find_ide_dir)"
  if [[ -z "$target" ]]; then
    echo "No IntelliJ IDEA config directory found under $JB_ROOT; start IntelliJ IDEA once, then rerun"
    echo "Install IntelliJ IDEA via JetBrains Toolbox, start it once, then run ./bootstrap.sh intellij"
    exit 3
  fi

  if [[ "$1" == install ]]; then
    echo "Close IntelliJ IDEA before installing; it overwrites these files when it quits."
    echo "Target: $target"
    copy_config "$target"
    install_plugins
  else
    echo "Exporting from: $target"
    export_config "$target"
  fi
}

main "$@"
