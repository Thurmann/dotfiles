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

## Tools and scripts

The [technical specification](Tech_Spec.md) describes what each file manages, where it is linked or
copied, and how the scripts work. Everyday commands:

- **IntelliJ**: install IntelliJ IDEA via JetBrains Toolbox and start it once, so its config folder
  exists, then run `./bootstrap.sh intellij`. Without that folder the step fails. After changing
  settings in the IDE, run `scripts/intellij.sh export` to copy them back into the repo. Close IntelliJ
  before either one.
- **IntelliJ JDKs**: `python3 scripts/intellij_mise_jdks.py` points IntelliJ's Java SDKs at the
  mise-installed JDKs. Quit IntelliJ first, or pass `--force`. `--dry-run` prints the plan and writes
  nothing; `--no-install` skips installing missing JDKs. The script prints the path of the backup it
  makes.
- **iTerm2**: `scripts/iterm2.py export` saves the shared preferences to the repo, and
  `scripts/iterm2.py import` applies them. Quit iTerm2 first, or pass `--force` to import anyway. Import
  prints the path of the backup of your current settings.
- **cheat**: `cheat -l` lists the personal cheatsheets, `cheat <name>` shows one and `cheat -e <name>`
  adds or edits one; new sheets land in the repo.
- **Claude Code**: `claude/settings.json` is copied only when `~/.claude/settings.json` does not exist
  yet, so later changes made by Claude Code are kept.

## Machine-local files

Some settings belong to one machine and are not committed. Keep them in these files, which the shell and
git read if they exist:

- `~/.gitconfig.local`: your git identity. The `symlink` step creates it; set `GIT_USER_NAME` and
  `GIT_USER_EMAIL` to skip the questions. See the [spec](Tech_Spec.md#git-ssh-and-github) for how it
  finds the values.
- `~/.exports.local`: extra environment variables. Start from `exports.local.example`:

  ```sh
  cp ~/workspace/dotfiles/exports.local.example ~/.exports.local
  ```

- `~/.config/fish/local.fish`: machine-specific fish settings. Start from `fish-local.example.fish`:

  ```sh
  cp ~/workspace/dotfiles/fish-local.example.fish ~/.config/fish/local.fish
  ```

- `~/.compiled-exports`: generated by `jetty`, not edited by hand.

## Skills

`./bootstrap.sh skills` clones `git@github.com:Thurmann/skills.git` into `~/workspace/skills` if it is
missing, then runs its installer to install the agent skills. Details are in the
[spec](Tech_Spec.md#agent-skills).

Review the files before using them on your own machine, and remove anything you do not need.
