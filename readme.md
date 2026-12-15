# Christian's dotfiles

Set up a macOS machine: Homebrew packages, zsh with oh-my-zsh, symlinked config files, mise runtimes,
GitHub access, IntelliJ, iTerm2 and macOS defaults.

## Quick start

1. Clone the repo to `~/workspace/dotfiles` over HTTPS. A new Mac does not have SSH keys yet, so this
   needs no setup. If `git` is not installed, macOS offers to install the Xcode Command Line Tools
   first; accept, wait for the install to finish, and run the clone again.

   ```sh
   git clone https://github.com/Thurmann/dotfiles.git ~/workspace/dotfiles
   cd ~/workspace/dotfiles
   ```

2. Run everything, answering each prompt, or use `-y` to answer yes to all of them:

   ```sh
   ./bootstrap.sh all
   ./bootstrap.sh -y all
   ```

   `all` runs every step even when one fails, then prints `Failed steps: ...` and exits non-zero.

3. Once the `github` step has created your SSH key, switch the checkout to SSH:

   ```sh
   git remote set-url origin git@github.com:Thurmann/dotfiles.git
   ```

Run `./bootstrap.sh` with no arguments to list the commands. Each step can also be run on its own,
for example `./bootstrap.sh symlink` after editing a config file.

## Commands

| Command     | What it does                                                                                 |
| ----------- | -------------------------------------------------------------------------------------------- |
| `all`       | Runs init, tools, shell, symlink, mise, github, skills, intellij, iterm2 and macos in order  |
| `init`      | Creates `~/workspace`                                                                        |
| `tools`     | Installs Homebrew if missing, then the packages in the `Brewfile` (macOS)                    |
| `shell`     | Installs oh-my-zsh and its plugins, adds Homebrew zsh to `/etc/shells` and makes it the login shell |
| `symlink`   | Links the dotfiles into `$HOME` and seeds `~/.claude/settings.json`                          |
| `mise`      | Links `.config/mise/config.toml` and installs the runtimes listed in it                      |
| `github`    | Logs in to `gh`, creates an SSH key for GitHub and clones all your repos into `~/workspace` |
| `skills`    | Clones `Thurmann/skills` into `~/workspace/skills` and installs its agent skills             |
| `intellij`  | Copies the IntelliJ config into place and installs its plugins                               |
| `iterm2`    | Imports the iTerm2 preferences from the repo (macOS)                                         |
| `macos`     | Applies the macOS defaults in `macos-defaults.sh` (macOS)                                    |
| `nvim`      | Links only the LazyVim config into `~/.config/nvim`                                          |
| `jetty`     | Sets up jetty and `~/.compiled-exports` (not part of `all`)                                  |

Existing files that a command would replace are moved aside to `<name>.<timestamp>.bak`, so running a
command twice does not create more backups.

## What is managed

- **Shell**: `.zshenv`, `.zprofile` and `.zshrc` for zsh, `.bash_profile` for bash, and `.config/fish/`
  for fish. Shared aliases and functions live in `.aliases`, `.functions` and `.exports`.
- **mise**: `.config/mise/config.toml` pins the Java (Temurin 21, 25, 27, 17 and 11; 21 is the
  default), Node, Go, Python, Gradle, Kotlin, Scala and Maven versions.
- **Neovim**: `nvim/` is the LazyVim config, linked to `~/.config/nvim`.
- **IntelliJ**: `intellij/config/` holds the keymap, code style, colors and options as plain text, and
  `intellij/plugins.txt` lists the plugins. JetBrains Settings Sync is not used. `scripts/intellij.sh`
  has two modes: `install` copies the files into the newest IntelliJ config folder, and `export` copies
  them back from it. Close IntelliJ before running either one. IntelliJ must be set up first: install
  IntelliJ IDEA via JetBrains Toolbox, start it once so its config folder exists, then run
  `./bootstrap.sh intellij`. Without that folder the script exits with status 3 and the step fails.
- **IntelliJ JDKs**: `python3 scripts/intellij_mise_jdks.py` points each Java SDK in IntelliJ's `jdk.table.xml`
  at the mise-installed Temurin JDK with the same major version, installing it with mise if missing. SDK names
  stay the same, so projects follow automatically. Quit IntelliJ first (it overwrites the file on exit), or pass
  `--force`. `--dry-run` prints the plan and writes nothing; `--no-install` skips the mise install step.
  The previous file is backed up as `jdk.table.xml.<timestamp>.bak` next to it, and the path is printed.
- **iTerm2**: `scripts/iterm2.py export` saves an allowlist of preferences (profiles, key map, window
  arrangements) to `iterm2/com.googlecode.iterm2.plist`, and `scripts/iterm2.py import` applies them.
  Quit iTerm2 first, or pass `--force` to import anyway. Before an import overwrites existing settings,
  the current ones are saved to `~/Library/Preferences/com.googlecode.iterm2.<timestamp>.bak.plist`,
  and the script prints that path. The repo does not use iTerm2's custom prefs
  folder because iTerm2 would then write all of its machine state, and anything secret in it, into this
  public repo. Paths under your home directory are stored as `@HOME@`.
- **Zed**: `.config/zed/settings.json`.
- **cheat**: `.config/cheat/conf.yml` and the personal cheatsheets in `.config/cheat/cheatsheets/personal`
  (`az`, `kubectl`, `gh`, `git`, `ssh`, `keyboard`) are linked into `~/.config/cheat`. Run `cheat -l` to list them,
  `cheat <name>` to view one and `cheat -e <name>` to add or edit one; new sheets land in the repo.
- **Git, SSH and gh**: `git/.gitconfig` and `git/ignore`, `ssh/config`, and `.config/gh/config.yml`. GitHub
  is used over SSH only.
- **Claude Code**: `claude/settings.json` is copied to `~/.claude/settings.json` only when that file does
  not exist yet, so later changes made by Claude Code are kept.
- **Agent rules**: `.config/agents/AGENTS.md` holds the rules for every coding agent in every project
  (never commit to or rewrite the default branch; anything goes on your own branches). It is linked to
  `~/.config/agents/AGENTS.md` and `~/.codex/AGENTS.md`, and `claude/CLAUDE.md`, linked to
  `~/.claude/CLAUDE.md`, imports it.

## Machine-local files

Some settings belong to one machine and are not committed. Keep them in these files, which the shell and
git read if they exist:

- `~/.gitconfig.local`: your git identity, included last by the tracked git config. The `symlink` step
  creates it from `GIT_USER_NAME` and `GIT_USER_EMAIL`, from an existing `~/.gitconfig`, or by asking.
  With `-y` and none of those, it prints a warning and writes nothing.
- `~/.exports.local`: extra environment variables. Start from `exports.local.example`:

  ```sh
  cp ~/workspace/dotfiles/exports.local.example ~/.exports.local
  ```

- `~/.compiled-exports`: generated by `jetty`, not edited by hand.

## Skills

`./bootstrap.sh skills` clones `git@github.com:Thurmann/skills.git` into `~/workspace/skills` if it is
missing, then runs its installer, which symlinks the agent skills into `~/.agents/skills` and
`~/.claude/skills`.

Review the files before using them on your own machine, and remove anything you do not need.
