# Technical specification: dotfiles

This is the technical reference for the macOS dotfiles repository. It covers the repository's
structure, how its parts reach the machine, and the logic of its scripts. For setup and everyday use,
see the [readme](readme.md).

## Overview

The repository is configuration plus a few setup scripts, and has no application code. One entry
point, `bootstrap.sh`, turns a fresh Mac into a configured machine. It runs independent **steps**,
each of which puts one area of configuration in place. A step does this in one of four ways:

- **Link:** a tracked file or directory is symlinked into `$HOME`, so edits in either place are the
  same edit and are tracked by git. Used for shell, git, ssh, gh, mise, starship, Zed, cheat, Neovim
  and agent-rule files.
- **Copy:** a tracked file is copied once because the target application rewrites it itself
  (Claude Code settings, IntelliJ config). IntelliJ changes are brought back with
  `scripts/intellij.sh export`; Claude Code settings are only seeded, never synced back.
- **Import/export through `defaults`:** iTerm2 preferences go through `defaults export`/`defaults import`
  with an allowlist (`scripts/iterm2.py`); macOS defaults are written with `defaults write`.
- **Install:** packages and runtimes are installed by external tools from declarative lists
  (`Brewfile` for Homebrew, `.config/mise/config.toml` for mise, `intellij/plugins.txt` for IntelliJ
  plugins), and external repositories are cloned (oh-my-zsh plugins, every GitHub repo of the user,
  the `Thurmann/skills` repo).

Machine-specific values (git identity, extra exports, fish settings) are never tracked; the tracked
files include them from untracked local files when they exist (see
[Machine-local files](#machine-local-files)).

### Repository layout

| Path | Area | Reaches the machine by |
| --- | --- | --- |
| `bootstrap.sh` | entry point, all steps | run directly |
| `Brewfile`, `brew-install.sh` | Homebrew packages | `tools` step |
| `.zshenv`, `.zprofile`, `.zshrc`, `.bash_profile`, `.aliases`, `.functions`, `.exports`, `.config/fish/`, `.config/starship.toml` | shells and prompt | `symlink` step (links) |
| `.config/mise/config.toml` | language runtimes | `symlink` and `mise` steps |
| `git/`, `ssh/config`, `.config/gh/config.yml`, `scripts/github.sh` | git, SSH, GitHub | `symlink` and `github` steps |
| `.config/agents/AGENTS.md`, `claude/` | coding-agent rules, Claude Code | `symlink` step |
| (external `Thurmann/skills`) | agent skills | `skills` step |
| `nvim/` | Neovim (LazyVim) | `symlink` or `nvim` step |
| `.vimrc`, `.ideavimrc`, `.config/zed/settings.json` | Vim, IdeaVim, Zed | `symlink` step |
| `intellij/`, `scripts/intellij.sh`, `scripts/intellij_mise_jdks.py` | IntelliJ IDEA | `intellij` step; JDK script by hand |
| `iterm2/`, `scripts/iterm2.py` | iTerm2 | `iterm2` step |
| `macos-defaults.sh` | macOS system defaults | `macos` step |
| `.config/cheat/` | cheat config and sheets | `symlink` step |
| `jetty/`, `compiled-exports.sh` | local Jetty | `jetty` step (not in `all`) |
| `postgrest.sh`, `postgrest_secret.sh` | local PostgREST playground | run by hand |
| `bin/cloudutil` | jasypt helper | on PATH in fish |
| `exports.local.example`, `fish-local.example.fish` | templates for machine-local files | copied by hand |
| `tests/` | test suite | `bash tests/run.sh` |

### Bootstrap flow

`./bootstrap.sh all` runs the default steps in this order. Each step can also run on its own.

```mermaid
flowchart LR
    init["init<br/>~/workspace"] --> tools["tools<br/>Homebrew + Brewfile"]
    tools --> shell["shell<br/>oh-my-zsh, login shell"]
    shell --> symlink["symlink<br/>links + seeds"]
    symlink --> mise["mise<br/>runtimes"]
    mise --> github["github<br/>gh login, SSH key, clone repos"]
    github --> skills["skills<br/>clone + install skills"]
    skills --> intellij["intellij<br/>config + plugins"]
    intellij --> iterm2["iterm2<br/>import prefs"]
    iterm2 --> macos["macos<br/>defaults"]
```

The order carries the dependencies between steps: `tools` installs `brew`, `gh`, `mise`, `zsh`, fish
and the casks that later steps call; `github` creates the SSH key that `skills` needs to clone over
SSH; `intellij` needs an IntelliJ config folder, which exists only after IntelliJ has been started
once. The `nvim` and `jetty` steps are not part of `all`.

### External systems

| System | Used by | How |
| --- | --- | --- |
| Homebrew install script and formulae | `brew-install.sh` | `curl` + `brew bundle` over HTTPS |
| oh-my-zsh installer, zsh plugin repos | `bootstrap.sh shell` | `curl`, `git clone` over HTTPS |
| GitHub API and repos | `scripts/github.sh`, `bootstrap.sh skills` | `gh` CLI (OAuth, scope `admin:public_key`), `git clone` over SSH |
| mise registries | `bootstrap.sh mise`, `scripts/intellij_mise_jdks.py` | `mise install`, `mise where` |
| IntelliJ IDEA | `scripts/intellij.sh`, `scripts/intellij_mise_jdks.py` | files in `~/Library/Application Support/JetBrains/IntelliJIdea*`, `idea installPlugins` |
| macOS preferences | `scripts/iterm2.py`, `macos-defaults.sh` | `defaults` CLI, plist files |

## Bootstrap

**Purpose.** Run the setup of a Mac as named, repeatable steps.

**Interface.** `bootstrap.sh [-y|--yes] <command>`; the commands are `all`, `init`, `tools`, `shell`,
`symlink`, `mise`, `github`, `skills`, `intellij`, `iterm2`, `macos`, `nvim`, `jetty`, and
`-h`/`--help`. An unknown or missing command prints the usage and exits 1. `-y` (repeatable, before
the command) answers yes to every prompt and never reads stdin.

**Behavior and important logic.**

- Each command maps to a `cmd_<name>` function. Every step except `init`, `mise` and `all` asks one
  yes/no question first (`confirm`); answering anything other than `y`/`Y` skips the step with success.
- `all` runs `init tools shell symlink mise github skills intellij iterm2 macos` and continues past a
  failing step. It collects failures and ends with `Failed steps: <names>` and exit status 1.
- `tools`, `iterm2` and `macos` print a skip message and succeed on non-macOS systems.
- `link_file SRC DEST` is the one way files are linked: it skips a missing source, creates the parent
  directory, moves an existing real file or directory to `DEST.<YYYYmmddHHMMSS>.bak`, and replaces an
  existing symlink in place (`ln -sfn`). Running it twice therefore creates no further backups.
- `load_brew_env` puts Homebrew on PATH for this run when it is installed but not on PATH;
  `BREW_CANDIDATES` (space separated) overrides the locations it tries, for tests.
- `tools` with `-y` sets `NONINTERACTIVE=1` for the Homebrew installer. When Homebrew is missing it
  runs `sudo -v` up front (failing the step if that fails) and keeps the sudo timestamp fresh with a
  background `sudo -n -v` loop every 50 s while `brew-install.sh` runs, because the installer only
  uses `sudo -n`. The loop is stopped on every exit path, including Ctrl-C.
- `shell` installs oh-my-zsh only when `~/.oh-my-zsh` is missing (with `RUNZSH=no CHSH=no
  KEEP_ZSHRC=yes`, so the tracked `.zshrc` is kept), clones `zsh-syntax-highlighting` and
  `zsh-autosuggestions` into `$ZSH_CUSTOM/plugins` when missing, then makes zsh the login shell. It
  prefers Homebrew's zsh, adds it to `/etc/shells` with `sudo tee -a` when absent, and runs `chsh` only
  when the account's shell (read with `dscl`, not `$SHELL`) differs.
- `symlink` writes `~/.gitconfig.local` (see [Git, SSH and GitHub](#git-ssh-and-github)), links the
  files below and seeds Claude Code settings (see [Agent rules and Claude Code](#agent-rules-and-claude-code)).
- `mise` fails when `mise` is missing; otherwise it links `.config/mise/config.toml` itself (so it
  works without `symlink`) and runs `mise install` from `$HOME`.
- `github`, `intellij`, `iterm2` and `macos` delegate to `scripts/github.sh`, `scripts/intellij.sh
  install`, `scripts/iterm2.py import` and `macos-defaults.sh`. `skills` is described in
  [Agent skills](#agent-skills), `jetty` in [Jetty and compiled exports](#jetty-and-compiled-exports).

**Links created by `symlink`** (source in the repo → target):

| Source | Target |
| --- | --- |
| `.aliases`, `.bash_profile`, `.exports`, `.functions`, `.vimrc`, `.ideavimrc`, `.zprofile`, `.zshenv`, `.zshrc` | `~/<same name>` |
| `.config/fish/config.fish`, `alias.fish`, `export.fish` | `~/.config/fish/` |
| `.config/starship.toml`, `.config/mise/config.toml`, `.config/zed/settings.json`, `.config/gh/config.yml` | same path under `~/.config/` |
| `.config/cheat/conf.yml`, `.config/cheat/cheatsheets/personal` (directory) | same path under `~/.config/` |
| `.config/agents/AGENTS.md` | `~/.config/agents/AGENTS.md` and `~/.codex/AGENTS.md` |
| `nvim` (directory) | `~/.config/nvim` |
| `git/.gitconfig`, `git/ignore` | `~/.gitconfig`, `~/.config/git/ignore` |
| `claude/CLAUDE.md` | `~/.claude/CLAUDE.md` |
| `ssh/config` | `~/.ssh/config` (after creating `~/.ssh` with mode 700) |

**Data.** Reads the repo; writes the links and backups above, `~/workspace`, `~/.gitconfig.local`,
`~/.claude/settings.json`, `/etc/shells`, the login shell, and whatever the delegated scripts write.

**Dependencies.** All other features; `bash`, `git`, `curl`, and for later steps the tools installed by
`tools`.

**Relevant files.**
- `bootstrap.sh`: the command dispatcher and all step functions.
- `tests/test_bootstrap.sh`, `tests/test_review_round1.sh`, `tests/test_review_round2.sh`: its behavior.

## Homebrew packages

**Purpose.** Declare the command-line tools, apps and fonts of the machine and install them.

**Behavior.** `brew-install.sh` installs Homebrew from its official install script when `brew` is not
on PATH, loads `brew shellenv` from `/opt/homebrew` or `/usr/local`, runs `brew update`, then
`brew bundle --file Brewfile`. It runs with `set -euo pipefail`, so any failure fails the `tools`
step.

The `Brewfile` groups formulas (CLI tools such as `gh`, `git`, `neovim`, `ripgrep`, `eza`, `fzf`,
`cheat`, `starship`; build tools `mise`, `pnpm`, `rustup`, `shellcheck`; `postgresql@16`; shells
`fish`, `zsh`, `z`) and casks (development apps such as `iterm2`, `jetbrains-toolbox`, `orbstack`,
`claude-code`, `codex`; desktop apps; the JetBrains Mono fonts). Language runtimes are not in the
Brewfile; they come from [mise](#mise-runtimes). `Brewfile.lock.json` is ignored by git.

**Interface.** `bash brew-install.sh`, or `./bootstrap.sh tools`. Add or remove `brew`/`cask` lines and
rerun.

**Data.** Reads `Brewfile`; installs into the Homebrew prefix.

**Dependencies.** Network access, `curl`; on a fresh Mac, sudo (see [Bootstrap](#bootstrap)).

**Relevant files.**
- `Brewfile`: the package list.
- `brew-install.sh`: Homebrew install and `brew bundle`.

## Shell configuration

**Purpose.** One environment for zsh (the login shell), bash and fish: PATH, Homebrew, mise, prompt,
aliases and helper functions.

**Behavior and load order.**

- **zsh.** `.zshenv` runs for every zsh and only sources `~/.exports` and `~/.cargo/env`.
  `.zprofile` (login shells) loads `brew shellenv`, adds the JetBrains Toolbox scripts folder to PATH,
  sources OrbStack's init, and runs `mise activate zsh --shims`. `.zshrc` (interactive) loads
  oh-my-zsh with the `robbyrussell` theme and the plugins `git docker docker-compose
  zsh-syntax-highlighting zsh-autosuggestions ssh-agent` (falling back to plain `compinit` when
  oh-my-zsh is missing), sources `~/.functions` and `~/.aliases`, then the optional `z`, `kubectl`
  completion, `thefuck`, `starship` and `fzf` integrations when installed, prepends `~/.local/bin`, and
  runs the full `mise activate zsh`. It unsets `PAGER` and `LESS`, sets `CLOUDSDK_PYTHON` to Homebrew
  Python 3.12 when present, and defines the `cdx` alias for Codex.
- **bash.** `.bash_profile` loads Homebrew, bash completion, `bash-git-prompt` and `z`, then sources
  `~/.compiled-exports`, `~/.exports`, `~/.functions` and `~/.aliases` when present, sets shell options
  (`nocaseglob`, `histappend`, `cdspell`), adds SSH host completion from `~/.ssh/config`, prepends
  `~/.local/bin`, sources `~/.cargo/env` and runs `mise activate bash`.
- **fish.** `.config/fish/config.fish` sources `alias.fish` and `export.fish`, adds Homebrew and this
  repo's `bin/` (at `~/workspace/dotfiles/bin`) to PATH, sets the syntax colours, initializes
  starship and mise, and finally sources `~/.config/fish/local.fish` when it exists.
- **Shared files.** `.exports` sets `WORKSPACE`, `GOPATH` (and adds `$GOPATH/bin` to PATH), then
  sources `~/.exports.local`. `.aliases` holds aliases for listing (`ez`, `ezt`, `ezd`), Maven, Java
  version switching (`java11` … `java27` run `mise shell java@temurin-N`), Docker Compose, iTerm2
  (`itr`), `ft` for `search`, and `prl` for `practice -xst 1` (a PracticeCLI session that
  explains answers, shows the answer after the last try and allows one try per question, e.g.
  `prl example.json`), and `prld` for `practice -xsDt 1` (the same, plus the full report of
  every question and answer at the end). `.config/fish/alias.fish` and `export.fish` are the
  fish counterparts; the alias sets are similar but not identical (`ez`, `ezt`, `ezd`, `prl` and
  `prld` exist in both).
- **Functions** (`.functions`, zsh and bash):
  - `search [rg options] <pattern> [path...]` runs `rg` (or `grep -rnI` when `rg` is missing) and
    prints `path:line:text` matches relative to the current directory; it returns 1 when nothing
    matches. Up to 10 matches print directly; more open an `fzf` list with vim-style keys, and the
    marked `path:line` entries are printed on Enter. When stdout is not a terminal, or `fzf` is
    missing, all matches print as plain text.
  - `itc` replaces the current iTerm2 window with a new window from the `coding` arrangement: it finds
    this session's window with iTerm2's `it2` utility, opens the arrangement, closes the old window's
    other panes, then its own pane last.
- **Prompt.** `.config/starship.toml` sets the starship format, a Java module and a Kubernetes module
  with context aliases.

**Data.** Reads `~/.exports.local`, `~/.compiled-exports`, `~/.config/fish/local.fish`,
`~/.cargo/env`, `~/.ssh/config`; writes nothing.

**Dependencies.** [Bootstrap](#bootstrap) (`shell` installs oh-my-zsh, `symlink` links the files),
[Homebrew packages](#homebrew-packages), [mise runtimes](#mise-runtimes).

**Relevant files.**
- `.zshenv`, `.zprofile`, `.zshrc`: zsh.
- `.bash_profile`: bash.
- `.config/fish/config.fish`, `.config/fish/alias.fish`, `.config/fish/export.fish`: fish.
- `.exports`, `.aliases`, `.functions`: shared exports, aliases, functions.
- `.config/starship.toml`: prompt.
- `tests/test_shell.sh`, `tests/test_cheat.sh`: shell and alias checks.

## mise runtimes

**Purpose.** Pin the language runtimes and build tools in one global mise config instead of Homebrew or
sdkman.

**Behavior.** `.config/mise/config.toml` lists Java (Temurin 21, 25, 27, 17 and 11; the first entry,
21, is the default), Node LTS, the latest Go, Python 3.12, the latest Gradle, Kotlin and Maven, and
Scala 3. The `mise` step installs them. The shells activate mise (see
[Shell configuration](#shell-configuration)); the `java<N>` aliases switch the current shell's Java.

**Interface.** `./bootstrap.sh mise`; `mise install`; `java11` … `java27`; `javas` (zsh and bash only).

**Data.** Reads the config; installs into mise's data directory (`~/.local/share/mise` by default).

**Dependencies.** `mise` from the [Brewfile](#homebrew-packages). [IntelliJ JDKs](#intellij-jdks)
points IntelliJ at these Java installs.

**Relevant files.**
- `.config/mise/config.toml`: the runtime list.
- `tests/test_mise.sh`: the `mise` step and the required versions.

## Git, SSH and GitHub

**Purpose.** Git defaults, SSH host settings, the `gh` CLI config, and a one-command GitHub setup that
leaves every repository cloned over SSH.

**Behavior.**

- `git/.gitconfig` sets `init.defaultBranch = main`, log and branch aliases (`s`, `lg`, `lg1`–`lg3`,
  `sbr`), `rebase.autoStash`, `core.excludesFile = ~/.config/git/ignore`, and includes
  `~/.gitconfig.local` last. It holds no identity.
- The `symlink` step creates `~/.gitconfig.local` with `[user] name/email` when it does not exist,
  taking the values from `GIT_USER_NAME`/`GIT_USER_EMAIL`, then from a real (non-symlink)
  `~/.gitconfig`, then by asking. With `-y` and no values it warns and writes nothing.
- `ssh/config` includes OrbStack's SSH config first, then sets `github.com` and `codeberg.org` to use
  `~/.ssh/githubkey` and `~/.ssh/codebergkey`, the macOS keychain (`UseKeychain`, guarded by
  `IgnoreUnknown`), and `StrictHostKeyChecking accept-new`.
- `.config/gh/config.yml` sets `git_protocol: ssh` and the `co` alias.
- `scripts/github.sh` (the `github` step) is safe to rerun. It: (1) logs in to `gh` on the web with
  scope `admin:public_key`, or refreshes an existing login that lacks that scope; (2) sets the gh git
  protocol to SSH globally and for `github.com`; (3) creates `~/.ssh/githubkey` (ed25519, no
  passphrase) when missing; (4) uploads the public key titled with the short hostname unless a key with
  the same body is already listed; (5) clones every non-archived repo of the user (up to 1000) into
  `$WORKSPACE` (default `~/workspace`), skipping existing directories. It exits 1 when `gh` is missing,
  when the key upload fails (printing the `gh auth refresh` command to fix the scope), or when any clone
  fails; with `set -euo pipefail`, any other failing command also stops it.

**Interface.** `./bootstrap.sh github` or `bash scripts/github.sh`; environment `WORKSPACE`,
`GIT_USER_NAME`, `GIT_USER_EMAIL`.

**Data.** Writes `~/.gitconfig.local`, `~/.ssh/githubkey{,.pub}`, gh's config and auth, the uploaded
key on GitHub, and the clones under `~/workspace`.

**Dependencies.** `gh`, `git`, `ssh-keygen`; [Bootstrap](#bootstrap) links the config files.

**Relevant files.**
- `git/.gitconfig`, `git/ignore`: git config and global ignore file.
- `ssh/config`: SSH hosts.
- `.config/gh/config.yml`: gh config.
- `scripts/github.sh`: login, key, clone.
- `tests/test_scripts.sh`, `tests/test_hygiene.sh`: script behavior and config content.

## Agent rules and Claude Code

**Purpose.** Give every coding agent the same baseline rules, and give Claude Code its user settings.

**Behavior.** `.config/agents/AGENTS.md` holds the shared rules: never commit to or rewrite the
default branch, anything goes on the agent's own branches, and a project's own instructions win. It
is linked to `~/.config/agents/AGENTS.md` and `~/.codex/AGENTS.md` (read by Codex). `claude/CLAUDE.md`
is linked to `~/.claude/CLAUDE.md`; it adds Claude-specific shell notes and imports the shared rules
with `@~/.config/agents/AGENTS.md`. `claude/settings.json` (model and theme) is copied to
`~/.claude/settings.json` only when no file or link exists there, because Claude Code writes that file
itself.

**Interface.** The `symlink` step.

**Data.** Writes the two links, the `CLAUDE.md` link and, once, `~/.claude/settings.json`.

**Dependencies.** [Bootstrap](#bootstrap).

**Relevant files.**
- `.config/agents/AGENTS.md`: shared agent rules.
- `claude/CLAUDE.md`: Claude Code user instructions.
- `claude/settings.json`: seed settings.
- `tests/test_agents.sh`: links and import.

## Agent skills

**Purpose.** Install the agent skills that live in the separate `Thurmann/skills` repository.

**Behavior.** The `skills` step clones `git@github.com:Thurmann/skills.git` into `~/workspace/skills`
when that directory has no `.git`, then runs `python3 ~/workspace/skills/scripts/install-skills.py`.
That installer belongs to the skills repository; it links the skills into `~/.agents/skills` and
`~/.claude/skills`. Because the clone uses SSH, it needs the key from the `github` step.

**Interface.** `./bootstrap.sh skills`.

**Data.** Writes `~/workspace/skills` and the installer's links.

**Dependencies.** [Git, SSH and GitHub](#git-ssh-and-github); the skills repository's installer.

**Relevant files.**
- `bootstrap.sh`: `cmd_skills`.
- `tests/test_bootstrap.sh`: clone and installer call.

## Neovim

**Purpose.** A LazyVim-based Neovim configuration.

**Behavior.** `nvim/` is linked as a whole to `~/.config/nvim` (by `symlink` or the `nvim` step).
`init.lua` selects the native Ruff server for LazyVim's Python extra
(`vim.g.lazyvim_python_ruff = "ruff"`) and loads `config/lazy.lua`, which bootstraps `lazy.nvim` from
GitHub on first start and loads LazyVim with the TypeScript extra and the local `plugins` folder. The
LazyVim extras enabled from its UI are recorded in `lazyvim.json` (Prettier, ESLint, and the Java, JSON,
Markdown, Python, Tailwind, TypeScript and YAML language extras). `lua/plugins/lsp.lua` adds the
`ruff` server (`ruff server`) and `kotlin_language_server` to `nvim-lspconfig`. `lua/config/options.lua`,
`keymaps.lua` and `autocmds.lua` hold no changes beyond LazyVim's defaults, and
`lua/plugins/example.lua` returns an empty spec. `lazy-lock.json` pins the plugin versions.

**Interface.** `./bootstrap.sh nvim`; `nvim`; `:Lazy`, `:LazyExtras`.

**Data.** Reads the config; lazy.nvim writes plugins to Neovim's data directory and updates
`lazy-lock.json` in the repo through the link.

**Dependencies.** `neovim` from the [Brewfile](#homebrew-packages); `ruff`, language servers and git at
runtime.

**Relevant files.**
- `nvim/init.lua`: entry point.
- `nvim/lua/config/lazy.lua`: lazy.nvim bootstrap and LazyVim setup.
- `nvim/lua/plugins/lsp.lua`: language servers.
- `nvim/lazyvim.json`, `nvim/lazy-lock.json`: extras and plugin lock.
- `nvim/stylua.toml`, `nvim/.neoconf.json`: formatter and neoconf settings.
- `nvim/README.md`: short pointer to this chapter.

## Vim, IdeaVim and Zed

**Purpose.** Editor settings for plain Vim, the IdeaVim plugin in IntelliJ, and Zed.

**Behavior.** `.vimrc` turns on syntax highlighting and line numbers and adds fzf to the runtime
path. `.ideavimrc` sets editor options, enables IdeaVim plugins (commentary, surround,
highlightedyank, sneak, NERDTree, EasyMotion, which-key, multiple-cursors), uses Space as the leader key, and maps leader
sequences to IntelliJ actions with which-key descriptions. `.config/zed/settings.json` enables Vim mode,
the JetBrains base keymap, fonts and themes, and the Codex agent server.

**Interface.** Linked by the `symlink` step; read by the editors on start.

**Data.** Read only.

**Dependencies.** [Bootstrap](#bootstrap); IdeaVim and which-key plugins from
[IntelliJ config and plugins](#intellij-config-and-plugins).

**Relevant files.**
- `.vimrc`: Vim.
- `.ideavimrc`: IdeaVim options and leader mappings.
- `.config/zed/settings.json`: Zed.
- `tests/test_hygiene.sh`: IdeaVim mapping checks.

## IntelliJ config and plugins

**Purpose.** Keep the IntelliJ IDEA keymap, code style, colours and options as plain text in the
repository, without JetBrains Settings Sync.

**Behavior.** `scripts/intellij.sh install|export` works on the newest `IntelliJIdea*` folder under
`$JETBRAINS_CONFIG_ROOT` (default `~/Library/Application Support/JetBrains`), chosen with `sort -V`.
Without such a folder it prints how to create it (install IntelliJ via JetBrains Toolbox and start it
once) and exits 3.

- `install` copies every file under `intellij/config/` to the same relative path in that folder. An
  existing file that differs is first moved to `<file>.<YYYYmmddHHMMSS>.bak`. It then reads plugin ids
  from `intellij/plugins.txt` (one per line, `#` comments and blank lines ignored) and runs
  `idea installPlugins <ids>`. A missing `idea` launcher or a failing install is not fatal: the ids
  are printed for manual install.
- `export` copies the live files back over the tracked ones and skips files the IDE folder does not
  have. Only files already tracked are exported.

IntelliJ overwrites these files when it quits, so it must be closed during either mode.

**Interface.** `./bootstrap.sh intellij` (install), `bash scripts/intellij.sh export`;
`JETBRAINS_CONFIG_ROOT`; exit status 1 for bad usage, 3 for a missing config folder.

**Data.** Reads and writes `intellij/config/**` and the IDE config folder; reads
`intellij/plugins.txt`.

**Dependencies.** IntelliJ IDEA (via `jetbrains-toolbox` from the [Brewfile](#homebrew-packages)); the
`idea` launcher from Toolbox's shell scripts, which `.zprofile` adds to PATH.

**Relevant files.**
- `scripts/intellij.sh`: install and export.
- `intellij/config/`: keymaps, code styles, colour scheme, UI and IdeaVim options.
- `intellij/plugins.txt`: Marketplace plugin ids.
- `tests/test_iterm2_intellij.sh`, `tests/test_scripts.sh`: behavior.

## IntelliJ JDKs

**Purpose.** Point every Java SDK defined in IntelliJ at the mise-installed Temurin JDK of the same
major version, without renaming the SDKs, so projects that reference an SDK by name follow
automatically.

**Behavior and important logic.** `scripts/intellij_mise_jdks.py` edits
`<config>/options/jdk.table.xml` of the newest `IntelliJIdea*` folder (numeric version sort, so 2025.10
comes after 2025.3), or of `--config-dir`. The file is edited as text, block by block, so everything
outside the changed `<jdk>` blocks keeps its exact formatting.

- Only blocks of type `JavaSDK` are considered. A block already under mise's installs directory
  (`$MISE_DATA_DIR/installs`, default `~/.local/share/mise/installs`) is left alone.
- The major version comes from the block's `<version>` (`1.8.x` gives 8, otherwise the first number)
  and, failing that, from the home path (`.../21.0.2-tem` gives 21).
- The target home is `mise where java@temurin-<major>`; when missing it is installed with `mise
  install` unless `--no-install` or `--dry-run` is given.
- Repointing replaces the old home in `homePath` and in every `jrt://` and `src.zip` root, writes paths
  under the home directory with IntelliJ's `$USER_HOME$` macro, sets `<version>` from the JDK's
  `release` file, and drops duplicate root lines inside a composite root.
- Every SDK prints one line (repointed, already on mise, or skipped with the reason), followed by a
  `Left unchanged:` summary of the skipped ones.
- Before writing, the old file is copied to `jdk.table.xml.<YYYYmmddHHMMSS>.bak` and the path is
  printed. Nothing is written when nothing changed or with `--dry-run`.

**Interface.** `python3 scripts/intellij_mise_jdks.py [--config-dir DIR] [--dry-run] [--no-install]
[--force]`. Exit 0 on success, 1 when no config folder or `jdk.table.xml` exists, 2 when IntelliJ is
running (detected with `pgrep`) and neither `--force` nor `--dry-run` is given. Environment
`JETBRAINS_CONFIG_ROOT`, `MISE_DATA_DIR`.

**Data.** Reads and writes `jdk.table.xml` and its backup; reads each JDK's `release` file.

**Dependencies.** [mise runtimes](#mise-runtimes); IntelliJ IDEA. Not run by `bootstrap.sh`.

**Relevant files.**
- `scripts/intellij_mise_jdks.py`: the script.
- `tests/test_intellij_jdks.sh`: behavior against a fixture config.

## iTerm2 preferences

**Purpose.** Share a chosen part of the iTerm2 preferences (profiles, key map, window arrangements and
a few global options) through the public repository, without leaking machine state.

**Behavior and important logic.** `scripts/iterm2.py` works on the `com.googlecode.iterm2` defaults
domain through `defaults export`/`defaults import`.

- Only keys in a fixed allowlist are exported or imported: `New Bookmarks`, `Default Bookmark Guid`,
  `GlobalKeyMap`, `Window Arrangements`, `Default Arrangement Name`, `OpenArrangementAtStartup`,
  `OpenNoWindowsAtStartup`, `PromptOnQuit`, `OnlyWhenMoreTabs`, `AllowClipboardAccess`,
  `PointerActions`.
- `export` drops per-session runtime keys (hosts, directories, environment, commands, session GUIDs,
  and similar) anywhere under `Window Arrangements`, replaces the home directory prefix in every string
  with `@HOME@`, and writes a sorted XML plist. It fails when no allowlisted key exists.
- `import` refuses while iTerm2 is running unless `--force`. When live preferences exist it first saves
  them to `~/Library/Preferences/com.googlecode.iterm2.<YYYYmmddHHMMSS>.bak.plist` and prints the path.
  It overlays the repo's allowlisted keys, with `@HOME@` replaced by this machine's home, on the live
  preferences, and imports the result. Keys outside the allowlist stay as they are.
- iTerm2's custom preferences folder is deliberately not pointed at the repo: iTerm2 would then write
  all of its state, including anything secret, into this public repository.

The tracked plist contains the `coding` arrangement (one tab, three panes), which the `itr` alias and
`itc` function open (see [Shell configuration](#shell-configuration)).

**Interface.** `python3 scripts/iterm2.py export [--file PATH]`, `python3 scripts/iterm2.py import
[--file PATH] [--force]`; the default file is `iterm2/com.googlecode.iterm2.plist`. Import exits 1 when
the file is missing and 2 when iTerm2 is running.

**Data.** Reads and writes the iTerm2 defaults domain, the repo plist and the backup plist.

**Dependencies.** macOS `defaults`, `pgrep`; iTerm2 from the [Brewfile](#homebrew-packages).

**Relevant files.**
- `scripts/iterm2.py`: export and import.
- `iterm2/com.googlecode.iterm2.plist`: the shared preferences.
- `tests/test_iterm2_intellij.sh`, `tests/test_scripts.sh`, `tests/test_review_round1.sh`: behavior.

## macOS defaults

**Purpose.** Apply a few system settings.

**Behavior.** `macos-defaults.sh` exits successfully without changes on other systems. On macOS it sets
fast key repeat and a short initial delay, turns off press-and-hold (so keys repeat instead of showing
the accent menu), shows all file extensions and hidden files in Finder, auto-hides the Dock, saves
screenshots to `~/Pictures/Screenshots` (created if needed), then restarts Finder, Dock and
SystemUIServer.

**Interface.** `./bootstrap.sh macos` or `bash macos-defaults.sh`.

**Data.** Writes `NSGlobalDomain`, `com.apple.finder`, `com.apple.dock` and `com.apple.screencapture`
defaults.

**Dependencies.** macOS `defaults`, `killall`.

**Relevant files.**
- `macos-defaults.sh`: the settings.
- `tests/test_scripts.sh`: behavior.

## cheat cheatsheets

**Purpose.** Personal command cheatsheets for the `cheat` CLI, tracked in the repo.

**Behavior.** `.config/cheat/conf.yml` sets `nvim` as editor, colours, pager, and two cheat paths:
`personal` (`~/.config/cheat/cheatsheets/personal`, linked to this repo, so sheets created with
`cheat -e` land in git) and `work` (`~/.config/cheat/cheatsheets/work`, machine-local, used when
created). Later paths win when two sheets share a name. The personal sheets are `az`, `gh`, `git`,
`keyboard`, `kubectl` and `ssh`; each starts with YAML front matter (syntax and tags).

**Interface.** `cheat -l`, `cheat <name>`, `cheat -e <name>`.

**Data.** Reads and writes the sheets through the link.

**Dependencies.** `cheat` from the [Brewfile](#homebrew-packages); the `symlink` step.

**Relevant files.**
- `.config/cheat/conf.yml`: cheat config.
- `.config/cheat/cheatsheets/personal/`: the sheets.
- `tests/test_cheat.sh`: sheets and links.

## Jetty and compiled exports

**Purpose.** Prepare a local Jetty base template and export `JETTY_HOME` for bash.

**Behavior.** The `jetty` step (not part of `all`) runs `jetty/jetty-init.sh`, which recreates
`~/jetty/template` with `srv-adm.sh` (from `jetty/srv-adm-jetty.sh`) and `start.ini` (from
`jetty/start-jetty.ini`), using paths relative to the current directory, so it must run from the
repository root. It then runs `compiled-exports.sh`, which deletes `~/.compiled-exports` and, only when Homebrew's
`jetty` is installed, recreates it with `export JETTY_HOME=<cellar>/<version>/libexec`. `.bash_profile`
sources that file. `srv-adm.sh` starts Jetty with the current directory as `JETTY_BASE`.

**Interface.** `./bootstrap.sh jetty`; `~/jetty/template/srv-adm.sh <jetty.sh command>`.

**Data.** Writes `~/jetty/template/` and `~/.compiled-exports`.

**Dependencies.** Homebrew `jetty` (not in the Brewfile).

**Relevant files.**
- `jetty/jetty-init.sh`: template setup.
- `jetty/srv-adm-jetty.sh`, `jetty/start-jetty.ini`: template files.
- `compiled-exports.sh`: `~/.compiled-exports`.

## PostgREST helpers

**Purpose.** A local PostgREST playground (the PostgREST tutorial's `todos` API) run by hand.

**Behavior.** `postgrest.sh {all|init|initdb|initconfig|start}`: `init` starts a `postgres` Docker
container named `postgrest` on port 5433; `initdb` waits 10 s and creates the `api.todos` table and
the `web_anon`, `authenticator` and `todo_user` roles; `initconfig` writes
`~/workspace/postgrest/postgrest.config`; `start` runs `postgrest` with it. The database password
comes from `POSTGRES_PASSWORD` (default `postgres`). `postgrest_secret.sh {all|create|request|add_secret
<secret>}`: `create` prints a random 32-character secret; `add_secret <secret>` replaces the
`jwt-secret` line in the config (`POSTGREST_CONFIG` overrides the path); `all` does both; `request`
posts a todo to `http://localhost:3000/todos` with the JWT from `POSTGREST_TOKEN`.

**Interface.** The two scripts' subcommands; environment `POSTGRES_PASSWORD`, `POSTGREST_CONFIG`,
`POSTGREST_TOKEN`.

**Data.** Docker container and database; `~/workspace/postgrest/postgrest.config`.

**Dependencies.** Docker (`sudo docker`), `postgrest`, `curl`. Not run by `bootstrap.sh`.

**Relevant files.**
- `postgrest.sh`: container, schema, config, start.
- `postgrest_secret.sh`: JWT secret and test request.

## cloudutil

**Purpose.** A small command for encrypting a value with the jasypt Maven plugin.

**Behavior.** `bin/cloudutil encrypt <password> <value>` is meant to run
`mvn com.github.ulisesbocchio:jasypt-maven-plugin:3.0.4:encrypt-value` and print the `ENC(...)` line;
`test2` prints a test line. Known defect: the dispatcher calls `encrypt "$2" "$3"` while the function
reads its own `$2` and `$3`, so the value is used as the jasypt password and the value passed is empty;
the usage text also says `{test|test2}`. `bin/` is on PATH only in fish (`config.fish` adds
`~/workspace/dotfiles/bin`).

**Interface.** `cloudutil encrypt <password> <value>`, `cloudutil test2`.

**Data.** None besides Maven's output.

**Dependencies.** Maven.

**Relevant files.**
- `bin/cloudutil`: the script.

## Machine-local files

Values that belong to one machine are kept out of the repo and read from these untracked files when
they exist:

| File | Read by | Created by |
| --- | --- | --- |
| `~/.gitconfig.local` | `git/.gitconfig` (`[include]`, last) | `symlink` step, or by hand |
| `~/.exports.local` | `.exports` (zsh, bash) | by hand from `exports.local.example` |
| `~/.config/fish/local.fish` | `.config/fish/config.fish` | by hand from `fish-local.example.fish` |
| `~/.compiled-exports` | `.bash_profile` | `compiled-exports.sh` (`jetty` step) |
| `~/.config/cheat/cheatsheets/work/` | `.config/cheat/conf.yml` | by hand |

**Relevant files.**
- `exports.local.example`, `fish-local.example.fish`: templates.

## Tests

`bash tests/run.sh` runs every `tests/test_*.sh` file and sums the `PASS`/`FAIL` lines; it exits
non-zero when any test fails. There is no CI workflow; the suite is run locally.

Each test file sources `tests/lib.sh`, defines `test_*` functions and ends with `run_tests`. Every test
runs in a fresh sandbox: a temporary `HOME` and a stub `bin` directory first on PATH. Commands with side
effects (`brew`, `gh`, `ssh-keygen`, `defaults`, `killall`, `chsh`, `sudo`, `curl`, `mise`, `idea`,
`pgrep`, `osascript`, `open`, `docker`) are stubs that log their arguments to `$CALLS_LOG`, so tests
never touch the real machine or the network. `lib.sh` provides `stub`, `unstub`, `hide_command`,
`called` and assertions such as `assert_eq`, `assert_link` and `assert_file`.

| File | Covers |
| --- | --- |
| `tests/test_bootstrap.sh` | `bootstrap.sh` commands, links, backups, `-y` |
| `tests/test_review_round1.sh`, `tests/test_review_round2.sh` | review fixes: gh scopes, Java aliases, iTerm2 keys and backups, failure reporting, login shell, sudo keepalive, readme quick start |
| `tests/test_shell.sh` | shell, fish, mise and tool config files |
| `tests/test_mise.sh` | the `mise` step and runtime list |
| `tests/test_agents.sh` | agent rule links and import |
| `tests/test_cheat.sh` | cheat config, sheets and listing aliases |
| `tests/test_scripts.sh`, `tests/test_iterm2_intellij.sh` | `scripts/github.sh`, `scripts/intellij.sh`, `scripts/iterm2.py`, `macos-defaults.sh` |
| `tests/test_intellij_jdks.sh` | `scripts/intellij_mise_jdks.py` |
| `tests/test_hygiene.sh` | secrets and personal data, config content |

## Security and hygiene

The repository is public. Tracked files must not contain secrets or personal data:
`tests/test_hygiene.sh` fails on a Gmail address, GitHub token prefixes, an OpenSSH private key, or an
absolute home path outside `tests/`, and `tests/test_review_round1.sh` fails on machine identity names
and the company logstash host. The design keeps machine-specific and secret values out of git:
the git identity lives in `~/.gitconfig.local`; iTerm2 is synced through an allowlist with `@HOME@`
instead of its full preferences; the PostgREST password and token come from the environment; SSH
private keys stay in `~/.ssh`. `.gitignore` excludes IDE project files, logs, `Brewfile.lock.json`
and fish completions.
