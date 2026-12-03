#!/usr/bin/env python3
"""Point IntelliJ's Java SDKs at the mise-installed Temurin JDK of the same major version.

SDK names stay the same, so projects that reference them in .idea/misc.xml follow automatically.
jdk.table.xml is edited as text, not re-serialized, so the rest of the file keeps its formatting.
Quit IntelliJ IDEA first: it rewrites jdk.table.xml when it exits.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
from collections import namedtuple
from datetime import datetime

BLOCK_RE = re.compile(r"<jdk\b.*?</jdk>", re.S)
TYPE_RE = re.compile(r'<type value="([^"]*)"')
NAME_RE = re.compile(r'<name value="([^"]*)"')
VERSION_RE = re.compile(r'<version value="([^"]*)"')
HOME_RE = re.compile(r'<homePath value="([^"]*)"')
VERSION_SUB_RE = re.compile(r'(<version value=")[^"]*(")')
RELEASE_RE = re.compile(r'^JAVA_VERSION="([^"]+)"', re.M)
JRT_ROOT_RE = re.compile(r'jrt://[^"!]*!/')
SRC_ROOT_RE = re.compile(r'(jar|file)://[^"!]*?/lib/src\.zip(?=[!"])')
ROOT_LINE_RE = re.compile(r'\s*<root url="[^"]*" type="simple" />$')

Ctx = namedtuple("Ctx", "home mise_dir install")
Entry = namedtuple("Entry", "text skipped")


def version_key(name):
    """Sorts config folder names by their numbers, so 2025.10 comes after 2025.3."""
    return tuple(int(part) for part in re.findall(r"\d+", name))


def newest_config_dir(root):
    """The newest IntelliJIdea* folder under root, or None."""
    if not os.path.isdir(root):
        return None
    names = [n for n in os.listdir(root) if n.startswith("IntelliJIdea") and os.path.isdir(os.path.join(root, n))]
    return os.path.join(root, max(names, key=version_key)) if names else None


def config_dir_for(args):
    if args.config_dir:
        return args.config_dir
    default_root = os.path.join(os.path.expanduser("~"), "Library", "Application Support", "JetBrains")
    return newest_config_dir(os.environ.get("JETBRAINS_CONFIG_ROOT") or default_root)


def intellij_running():
    result = subprocess.run(
        ["pgrep", "-f", "IntelliJ IDEA"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False
    )
    return result.returncode == 0


def field(pattern, block):
    match = pattern.search(block)
    return match.group(1) if match else None


def major_from_version(version):
    """'1.8.0_392' gives 8; 'Eclipse Temurin 21.0.2' and 'java version "17.0.10"' give 21 and 17."""
    legacy = re.search(r"(?<![\d.])1\.(\d+)", version)
    if legacy:
        return int(legacy.group(1))
    plain = re.search(r"\d+", version)
    return int(plain.group()) if plain else None


def major_from_home(home):
    """'.../21.0.2-tem' gives 21; '.../temurin-17.jdk/...' gives 17; '.../current' gives None."""
    match = re.search(r"(?:^|[/-])(\d+)(?=[.+/-]|$)", home)
    return int(match.group(1)) if match else None


def major_of(block, old_home):
    version = field(VERSION_RE, block)
    if version:
        major = major_from_version(version)
        if major is not None:
            return major
    return major_from_home(old_home)


def expand(path, home):
    return path.replace("$USER_HOME$", home)


def compact(path, home):
    """Writes paths under the home directory with IntelliJ's $USER_HOME$ macro."""
    if path == home or path.startswith(home + os.sep):
        return "$USER_HOME$" + path[len(home):]
    return path


def run_mise(*args):
    try:
        return subprocess.run(["mise", *args], capture_output=True, text=True, check=False)
    except OSError:
        return None


def mise_where(spec):
    result = run_mise("where", spec)
    if result is None or result.returncode != 0 or not result.stdout.strip():
        return None
    return result.stdout.strip()


def resolve_home(major, ctx):
    """The mise home for temurin-MAJOR, installing it first if allowed. Returns (home, reason)."""
    spec = f"java@temurin-{major}"
    home = mise_where(spec)
    if home:
        return home, None
    if not ctx.install:
        return None, f"{spec} is not installed"
    print(f"Installing {spec} with mise ...")
    installed = run_mise("install", spec)
    if installed is None or installed.returncode != 0:
        return None, f"mise could not install {spec}"
    home = mise_where(spec)
    return (home, None) if home else (None, f"mise where {spec} failed after install")


def release_version(home):
    """The JDK version from the release file (JAVA_VERSION="x.y.z"), or None."""
    try:
        with open(os.path.join(home, "release"), encoding="utf-8") as release:
            match = RELEASE_RE.search(release.read())
    except OSError:
        return None
    return match.group(1) if match else None


def repoint(block, old_home, new_home, version):
    """Points homePath and every JDK root at new_home, then drops duplicate roots."""
    block = block.replace(old_home, new_home)
    block = JRT_ROOT_RE.sub(lambda m: f"jrt://{new_home}!/", block)
    block = SRC_ROOT_RE.sub(lambda m: f"{m.group(1)}://{new_home}/lib/src.zip", block)
    if version:
        block = VERSION_SUB_RE.sub(lambda m: m.group(1) + f"Eclipse Temurin version {version}" + m.group(2), block, 1)
    return drop_duplicate_roots(block)


def drop_duplicate_roots(block):
    """Removes a simple root line that repeats an earlier one in the same composite root."""
    kept, seen = [], set()
    for line in block.split("\n"):
        if '<root type="composite">' in line:
            seen = set()
        elif ROOT_LINE_RE.match(line):
            if line in seen:
                continue
            seen.add(line)
        kept.append(line)
    return "\n".join(kept)


def rewrite_block(block, ctx):
    """Returns (new block, Entry) for one <jdk> block; non-Java blocks give (block, None)."""
    if field(TYPE_RE, block) != "JavaSDK":
        return block, None
    name = field(NAME_RE, block)
    old_home = field(HOME_RE, block)
    if not old_home:
        return block, Entry(f"{name}: skipped (no homePath)", True)
    if expand(old_home, ctx.home).startswith(ctx.mise_dir + os.sep):
        return block, Entry(f"{name}: already on mise", False)
    major = major_of(block, old_home)
    if major is None:
        return block, Entry(f"{name}: skipped (cannot tell the Java version)", True)
    target, reason = resolve_home(major, ctx)
    if target is None:
        return block, Entry(f"{name}: skipped ({reason})", True)
    new_home = compact(target, ctx.home)
    new_block = repoint(block, old_home, new_home, release_version(target))
    return new_block, Entry(f"{name}: {old_home} -> {new_home}", False)


def rewrite_table(text, ctx):
    """Returns (new text, entries) for every JavaSDK block; other text is copied as it is."""
    pieces, entries, pos = [], [], 0
    for match in BLOCK_RE.finditer(text):
        pieces.append(text[pos:match.start()])
        block, entry = rewrite_block(match.group(0), ctx)
        pieces.append(block)
        if entry:
            entries.append(entry)
        pos = match.end()
    pieces.append(text[pos:])
    return "".join(pieces), entries


def parse_args(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--config-dir", help="IntelliJ config folder, e.g. .../IntelliJIdea2026.3 (default: newest)")
    parser.add_argument("--dry-run", action="store_true", help="print the plan and write nothing")
    parser.add_argument("--no-install", action="store_true", help="do not run mise install for missing JDKs")
    parser.add_argument("--force", action="store_true", help="run even if IntelliJ IDEA is running")
    return parser.parse_args(argv)


def write_table(path, old_text, new_text):
    """Backs up jdk.table.xml next to itself, then writes the new text."""
    backup = f"{path}.{datetime.now():%Y%m%d%H%M%S}.bak"
    shutil.copy2(path, backup)
    print(f"Backup: {backup}")
    with open(path, "w", encoding="utf-8", newline="") as table:
        table.write(new_text)


def report(entries):
    for entry in entries:
        print(entry.text)
    skipped = [entry.text.split(":", 1)[0] for entry in entries if entry.skipped]
    if skipped:
        print(f"Left unchanged: {', '.join(skipped)}")


def main(argv=None):
    args = parse_args(argv)
    config = config_dir_for(args)
    if config is None:
        print("No IntelliJIdea* config folder found. Start IntelliJ IDEA once, then run this again.", file=sys.stderr)
        return 1
    table = os.path.join(config, "options", "jdk.table.xml")
    if not os.path.isfile(table):
        print(f"No jdk.table.xml in {config}", file=sys.stderr)
        return 1
    if not args.dry_run and not args.force and intellij_running():
        print("Quit IntelliJ IDEA first (it overwrites jdk.table.xml when it exits), or pass --force", file=sys.stderr)
        return 2
    home = os.path.expanduser("~")
    mise_data = os.environ.get("MISE_DATA_DIR") or os.path.join(home, ".local", "share", "mise")
    ctx = Ctx(home, os.path.join(mise_data, "installs"), not (args.dry_run or args.no_install))
    with open(table, encoding="utf-8", newline="") as handle:
        old_text = handle.read()
    new_text, entries = rewrite_table(old_text, ctx)
    report(entries)
    if args.dry_run:
        print("Dry run: nothing written.")
    elif new_text == old_text:
        print("No changes; jdk.table.xml is left as it is.")
    else:
        write_table(table, old_text, new_text)
    print("Restart IntelliJ IDEA; projects keep their SDK names, so nothing else changes.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
