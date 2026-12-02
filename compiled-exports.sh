#!/usr/bin/env bash

# Rebuild ~/.compiled-exports, which .bash_profile sources when it exists.
# JETTY_HOME is only written when jetty is installed, so the file stays valid without it.
set -euo pipefail

rm -f "$HOME/.compiled-exports"

if brew list --versions jetty >/dev/null 2>&1; then
	jetty_version="$(brew list --versions jetty | awk '{print $NF}')"
	echo "export JETTY_HOME=$(brew --cellar jetty)/${jetty_version}/libexec" >> "$HOME/.compiled-exports"
fi
