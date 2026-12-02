#!/usr/bin/env python3
"""Export or import the allowlisted iTerm2 preferences.

The repo file keeps only the allowlisted keys, with the home directory written
as @HOME@ so it stays free of machine paths. iTerm2 is not pointed at the repo
(PrefsCustomFolder) because it would write all machine state back into it.
"""

import argparse
import os
import plistlib
import subprocess
import sys
import tempfile
from datetime import datetime

DOMAIN = "com.googlecode.iterm2"
ALLOWLIST = frozenset(
    {
        "New Bookmarks",
        "Default Bookmark Guid",
        "GlobalKeyMap",
        "Window Arrangements",
        "Default Arrangement Name",
        "OpenArrangementAtStartup",
        "OpenNoWindowsAtStartup",
        "PromptOnQuit",
        "OnlyWhenMoreTabs",
        "AllowClipboardAccess",
        "PointerActions",
    }
)
PLACEHOLDER = "@HOME@"
# Per-session state (hosts, working directories, GUIDs) that would make the arrangements
# machine-specific; it is dropped on export wherever it appears under "Window Arrangements".
SESSION_RUNTIME_KEYS = frozenset(
    {
        "Hosts",
        "Directories",
        "Environment",
        "Commands",
        "Hostname to Shell",
        "Name Controller State",
        "Session GUID",
        "Substitutions",
        "Key Labels",
    }
)
REPO_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_FILE = os.path.join(REPO_DIR, "iterm2", "com.googlecode.iterm2.plist")


def home_dir():
    return os.path.expanduser("~").rstrip("/")


def replace_home(value, old, new):
    """Replace the prefix `old` in every string of a nested plist value."""
    if isinstance(value, dict):
        return {key: replace_home(item, old, new) for key, item in value.items()}
    if isinstance(value, list):
        return [replace_home(item, old, new) for item in value]
    if isinstance(value, str):
        if value == old:
            return new
        if value.startswith(old + "/"):
            return new + value[len(old):]
    return value


def strip_runtime_keys(value):
    """Remove the per-session runtime keys from every nested dict of an arrangement."""
    if isinstance(value, dict):
        return {
            key: strip_runtime_keys(item)
            for key, item in value.items()
            if key not in SESSION_RUNTIME_KEYS
        }
    if isinstance(value, list):
        return [strip_runtime_keys(item) for item in value]
    return value


def read_current_prefs():
    """Return the live iTerm2 domain as a dict; a missing domain (fresh install) is empty."""
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "prefs.plist")
        result = subprocess.run(["defaults", "export", DOMAIN, path], check=False)
        if result.returncode != 0 or not os.path.exists(path):
            return {}
        with open(path, "rb") as handle:
            return plistlib.load(handle)


def write_plist(path, data):
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    with open(path, "wb") as handle:
        plistlib.dump(data, handle, fmt=plistlib.FMT_XML, sort_keys=True)


def iterm2_running():
    result = subprocess.run(
        ["pgrep", "-x", "iTerm2"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False
    )
    return result.returncode == 0


def cmd_export(args):
    prefs = read_current_prefs()
    selected = {key: value for key, value in prefs.items() if key in ALLOWLIST}
    if not selected:
        print(f"no allowlisted iTerm2 preferences found in {DOMAIN}", file=sys.stderr)
        return 1
    if "Window Arrangements" in selected:
        selected["Window Arrangements"] = strip_runtime_keys(selected["Window Arrangements"])
    write_plist(args.file, replace_home(selected, home_dir(), PLACEHOLDER))
    print(f"exported {len(selected)} keys to {args.file}")
    return 0


def merged_prefs(repo_file, current):
    """Overlay the allowlisted repo keys on the current prefs, restoring this machine's home."""
    with open(repo_file, "rb") as handle:
        repo = plistlib.load(handle)
    overlay = {key: value for key, value in repo.items() if key in ALLOWLIST}
    overlay = replace_home(overlay, PLACEHOLDER, home_dir())
    return {**current, **overlay}


# Keep the live prefs in a timestamped file in ~/Library/Preferences before import overwrites them.
def backup_current_prefs():
    folder = os.path.join(home_dir(), "Library", "Preferences")
    os.makedirs(folder, exist_ok=True)
    stamp = datetime.now().strftime("%Y%m%d%H%M%S")
    path = os.path.join(folder, f"{DOMAIN}.{stamp}.bak.plist")
    subprocess.run(["defaults", "export", DOMAIN, path], check=True)
    print(f"backed up current preferences to {path}")


def cmd_import(args):
    if not os.path.exists(args.file):
        print(f"missing {args.file}; run export on the machine that has the settings", file=sys.stderr)
        return 1
    if iterm2_running() and not args.force:
        print("quit iTerm2 first (run from another terminal) or pass --force", file=sys.stderr)
        return 2
    current = read_current_prefs()
    if current:
        backup_current_prefs()
    merged = merged_prefs(args.file, current)
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "prefs.plist")
        write_plist(path, merged)
        subprocess.run(["defaults", "import", DOMAIN, path], check=True)
    print(f"imported {len(merged)} keys into {DOMAIN}")
    return 0


def parse_args(argv):
    parser = argparse.ArgumentParser(description="Export or import the allowlisted iTerm2 preferences.")
    subparsers = parser.add_subparsers(dest="command", required=True)

    export_parser = subparsers.add_parser("export", help="write the repo plist from the live prefs")
    export_parser.add_argument("--file", default=DEFAULT_FILE, help="repo plist path")
    export_parser.set_defaults(handler=cmd_export)

    import_parser = subparsers.add_parser("import", help="apply the repo plist to the live prefs")
    import_parser.add_argument("--file", default=DEFAULT_FILE, help="repo plist path")
    import_parser.add_argument("--force", action="store_true", help="import even if iTerm2 is running")
    import_parser.set_defaults(handler=cmd_import)

    return parser.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    return args.handler(args)


if __name__ == "__main__":
    sys.exit(main())
