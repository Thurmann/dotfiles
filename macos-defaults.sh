#!/usr/bin/env bash

# Apply the macOS defaults used by this setup. Does nothing on other systems.
set -euo pipefail

if [ "$(uname -s)" != "Darwin" ]; then
	echo "Skipping macOS defaults: not running on macOS"
	exit 0
fi

# Faster key repeat, shorter initial delay, and hold-to-repeat instead of the accent menu
defaults write NSGlobalDomain KeyRepeat -int 2
defaults write NSGlobalDomain InitialKeyRepeat -int 15
defaults write NSGlobalDomain ApplePressAndHoldEnabled -bool false
defaults write NSGlobalDomain AppleShowAllExtensions -bool true

defaults write com.apple.finder AppleShowAllFiles -bool true
defaults write com.apple.dock autohide -bool true

# Keep screenshots out of the Desktop
screenshot_dir="$HOME/Pictures/Screenshots"
mkdir -p "$screenshot_dir"
defaults write com.apple.screencapture location -string "$screenshot_dir"

# Restart the apps that read these settings so the changes apply now
killall Finder Dock SystemUIServer >/dev/null 2>&1 || true
