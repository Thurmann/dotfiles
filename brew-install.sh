#!/usr/bin/env bash

# Install Homebrew if needed, then install everything listed in the Brewfile.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! command -v brew >/dev/null 2>&1; then
	echo "Homebrew not installed. Installing Homebrew..."
	/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
	for brew_bin in /opt/homebrew/bin/brew /usr/local/bin/brew; do
		if [ -x "$brew_bin" ]; then
			eval "$("$brew_bin" shellenv)"
			break
		fi
	done
fi

# Make sure we are using the latest Homebrew formula index
brew update

brew bundle --file "$DIR/Brewfile"
