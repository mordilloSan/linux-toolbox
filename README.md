# Linux Toolbox

[![Check](https://github.com/mordilloSan/linux-toolbox/actions/workflows/check.yml/badge.svg)](https://github.com/mordilloSan/linux-toolbox/actions/workflows/check.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

An opinionated installer for turning a fresh Linux environment into a ready-to-use development workstation.

## What it installs

| Area | Tools |
| --- | --- |
| System | Git, GitHub CLI, Make, zsh, archive utilities, and `awk` when missing |
| Runtimes | Latest Go with its editor and lint tools (gopls, Delve, impl, goplay, golangci-lint, deadcode, modernize, govulncheck), and latest Node.js LTS through NVM with `typescript-language-server` |
| Shell | ShellCheck, shfmt, jq, ripgrep, and actionlint |
| Prompt | zsh with antidote plugins (autosuggestions, syntax highlighting), cached completion and a long shared history, and the Starship prompt in zsh and bash; see [zsh and prompt](#zsh-and-prompt) |
| AI (optional) | Claude Code and/or Codex CLI, with Bubblewrap and socat for the agent sandbox (on Ubuntu 24.04 it also needs [an AppArmor profile](https://code.claude.com/docs/en/sandboxing#add-an-apparmor-profile-for-bubblewrap); the installer says so when it does), interface skills, `find-skills`, and selected Go skills for each selected agent. On apt and dnf systems Claude Code comes from Anthropic's signed package repository (the `latest` channel, or `stable` when `autoUpdatesChannel` is `stable` in `~/.claude/settings.json`), so system upgrades update it; a copy from the native installer is replaced. Other systems get the native installer. `context-handoff` is installed only with Codex. Claude Code also gets Anthropic's official `gopls-lsp` and `typescript-lsp` plugins (not pinned), which give it Go and TypeScript code intelligence, and the `superpowers`, `frontend-design` and `claude-code-setup` plugins from the same marketplace (not pinned either). The skills are pinned to reviewed commits. Claude Code also gets git guardrails (deny rules for the usual `git push`, `git tag` and `gh release create` commands, approval before `git commit` and `gh pr merge`, no Co-Authored-By trailers and no Claude Code footer on pull requests; other spellings such as `git -C dir push` are not matched), a hook that lints shell scripts and workflows after each edit, and `CLAUDE_CODE_TMPDIR` set to `~/.cache/claude-tmp` (unless you set it already), so its temporary files go to disk rather than to `/tmp`, which many systems keep in memory. |
| Releases | `gh-release-flow` and user-wide `make` targets |

The installer supports x86-64 and ARM64 on Ubuntu, Debian, Fedora, and RHEL 8 or newer (and compatible) distributions using `apt` or `dnf`.

## Install

Run the complete installer as your regular user:

```bash
curl -fsSL https://setup.engmariz.com | bash
```

With `wget`:

```bash
wget -qO- https://setup.engmariz.com | bash
```

The installer asks for `sudo` before making system changes. It starts with a menu that shows what is already installed:

```text
 [?] Components to install or update
     Up/Down move, Space or number toggles, Enter installs
   > [x]  1) System packages: git, gh, make, tar, zsh        installed
     [x]  2) Go                                              go1.27.2
     [x]  3) Node.js LTS through nvm                         v24.21.0
     [x]  4) Shell tools: jq, ShellCheck, rg, shfmt          installed
     [x]  5) zsh: Starship prompt, plugins, history          missing: starship
     [x]  6) GitHub release flow                             not installed
     [x]  7) Claude Code                                     2.1.296
     [x]  8) Codex CLI                                       not installed
     [x]  9) AI setup: skills, plugins, guidance, guardrails to update: skills, guidance
     [ ] 10) Git identity and GitHub sign-in                 Jane Doe, GitHub janedoe
     [ ] 11) Ubuntu cleanup: remove Snaps and all Snap data  Snap present
```

Components 1 to 9 start checked. Move with the arrow keys and toggle with Space, or press an item's number to toggle it (0 for item 10; item 11 by arrow keys and Space). Enter installs the checked items.

Items 7 and 8 install or update only the agents. Item 9 sets up the agents that are installed: their skills, the Claude Code plugins, the guidance block and the Claude Code settings. Its state reads `current`, or `to update:` with the parts that are missing or differ from what this version installs; ticking it brings them up to date without reinstalling an agent. Skills are compared with their pinned commits, the guidance and settings with what the installer would write. Plugins are not pinned, so they count as current once installed. The state is `no agent installed` when neither agent is present, and `unknown` when it could not be read. Git setup starts checked only when the Git name or email is missing or the GitHub CLI is not signed in; when checked, it runs both parts of [Git and GitHub setup](#git-and-github-setup) after the installs. The cleanup appears only on Ubuntu and starts unchecked. Without a terminal, the installer prints the list and uses the default selection, with Git setup unchecked.

Installed components are updated in place. Before a step replaces something you may have set up yourself, it asks first, and the default answer keeps what you have:

| Step | It asks before |
| --- | --- |
| System packages | Replacing a GitHub CLI package source that has different content |
| Go | Replacing another Go installation or a different `/etc/profile.d/go.sh` |
| Node.js | Installing next to a Node.js that nvm does not manage (one without `npx`, or older than 22.20, is not kept), or changing a custom nvm default |
| Shell tools | Adding a copy in `~/.local/bin` when the tool already exists elsewhere (a Snap copy does not count) |
| zsh and prompt | Adding a Starship in `~/.local/bin` when one exists elsewhere, replacing a `~/.zshrc` of your own (it keeps a backup), or making zsh your login shell |
| Release flow | Replacing a `~/.config/make/release-flow.mk` that has different content |
| Shell setup | Removing the lines nvm's installer added to `~/.bashrc` or `~/.zshrc`, which load nvm at every shell start |

To review the entrypoint first:

```bash
curl -fsSL https://setup.engmariz.com -o install.sh
less install.sh
bash install.sh
```

The Go step builds its tools from source with `go install`, as you, into Go's tools folder (`~/go/bin` unless you set `GOBIN` or `GOPATH`), the folder VS Code's Go extension uses too; the first run takes a few minutes. A tool that fails to build is reported with the command to retry, and the others still install.

## Shell setup

Every run ends by writing one file, `~/.config/linux-toolbox/env.sh`, that bash and zsh both read: one line in `~/.bashrc` loads it, and one in `~/.zshenv` when zsh is installed (`~/.zshenv` rather than `~/.zshrc`, so the zsh an editor starts to read PATH gets it too). It puts the installed tools on PATH: `~/.local/bin`, Go and the programs `go install` builds, and Node.js. It runs nothing else at start, so a new terminal opens as fast as without it. Open a new terminal after the first run.

The file is the installer's and is replaced on every run: keep your own settings in your shell's own files.

Node.js comes from `~/.nvm/versions/node/current`, a link to the version nvm's default names. nvm itself loads the first time you type `nvm` in a shell, not at every start, and after a command that can change the default (`nvm alias`, `nvm unalias`, `nvm install`, `nvm uninstall`) it moves the link, so the default applies at once to every shell and editor:

```bash
nvm alias default 24   # every shell, including those already open
nvm use 24             # this shell only
```

nvm's installer adds lines to `~/.bashrc` or `~/.zshrc` that load nvm in full at every start, which delays each new terminal; the installer no longer lets it add them, and asks before removing ones that are there.

Known limits: nvm's tab completion is not loaded in bash. A `GOBIN` set only with `go env -w` is not on PATH. If zsh is installed after a run, run the installer again to add its line.

## zsh and prompt

Item 5 installs [Starship](https://starship.rs) in `~/.local/bin` from its latest release, checked against the checksum published with it, and [antidote](https://github.com/mattmc3/antidote) in `~/.antidote`, which fetches the zsh plugins. Then it writes four files to `~/.config/linux-toolbox`, replaced on every run like `env.sh`:

| File | What it holds |
| --- | --- |
| `zshrc` | History (50,000 lines in memory, 10,000 on disk, shared by every open shell), the plugins, completion from a cache checked in full once a day, the aliases Ubuntu's `~/.bashrc` has, and the Starship prompt |
| `zsh_plugins.txt` | zsh-autosuggestions and zsh-syntax-highlighting, loaded just after the first prompt so a new terminal opens without waiting for them |
| `bashrc` | For bash: the same prompt, and the same history sizes; each command is saved as it ends, and an open shell reads other shells' commands at its next start |
| `starship.toml` | The prompt shows your user name everywhere, not only over SSH, and the path from your home folder |

One line in `~/.zshrc` and one in `~/.bashrc` read them; put your own settings below that line, so they win. A `~/.zshrc` that has its own setup is replaced only after you agree: the old one is kept as `~/.zshrc.bak`, and the lines gh release-flow added to it are carried over. When `~/.zshrc` reads the toolbox's file, the step also adds `skip_global_compinit=1` to `~/.zshenv`: on Ubuntu, `/etc/zsh/zshrc` would otherwise run its own, slower completion setup before yours, and skipping it nearly halves the time zsh takes to start. Remove that line too if you remove the toolbox's line from `~/.zshrc`, or Tab completion stops working. Your own `~/.zsh_plugins.txt` adds plugins to the toolbox's list, and your own `~/.config/starship.toml` replaces the toolbox's prompt settings.

Suggestions appear in grey as you type, taken from your history: Right arrow or End accepts one, and Tab still completes. Tab after `make` asks `make` for the targets, as bash does, so it also offers the [release flow's](#releases) `start-dev` and the others that `MAKEFILES` adds.

When your login shell is not zsh, the step asks whether to make it zsh (with `sudo chsh`); it applies from your next login.

## Options

Skip the linux-toolbox guidance block in `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`, and its permission rules and hooks in `~/.claude/settings.json`:

```bash
LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE=1 bash install.sh
```

Without this option, each run adds back those git rules if you removed them.

Skip the menu and the installer's own questions (sudo may still ask for your password; with no terminal it needs passwordless or recently cached sudo). This installs or updates components 1 to 9, keeps anything you set up yourself, and skips Git setup and the Ubuntu cleanup:

```bash
LINUX_TOOLBOX_NONINTERACTIVE=1 bash install.sh
```

Install the AI tools for a single agent directly (Node.js and jq must already be installed, for example by components 3 and 4):

```bash
./install-ai-tools.sh claude
./install-ai-tools.sh codex
```

Add `--cli` to install only the agent, `--setup` to set up an agent that is already installed, or `--status` to print the setup state that the menu shows without changing anything:

```bash
./install-ai-tools.sh --status
./install-ai-tools.sh --setup claude
```

## Git and GitHub setup

Configure both Git identity and GitHub authentication:

```bash
./setup-git.sh
```

Configure them separately:

```bash
./setup-git.sh identity
./setup-git.sh github
```

Existing Git name and email values are kept when you press Enter. GitHub CLI authenticates over HTTPS and becomes Git's credential helper.

## Ubuntu cleanup

Choose option 8 in the installer menu to run the cleanup. It removes Snap applications together with every user's Snap app data, with no backup: on Ubuntu Desktop that includes the Firefox and Thunderbird profiles, so back them up first. It also blocks `snapd` from being reinstalled, disables Ubuntu MOTD news, and purges `apport` (crash reporter), `multipath-tools` (SAN-only, spams the journal), `kdump-tools` (reserves crashkernel RAM) and `landscape-common` (the login sysinfo block; kept on hosts managed by Landscape). Tools that exist only as Snaps, for example a Snap Go or Node.js, are removed too, so keep their menu items checked to get the installer's own copies. On bare-metal installs where cloud-init has no datasource it also disables cloud-init (`/etc/cloud/cloud-init.disabled`); cloud, Proxmox and WSL hosts are left alone. This is destructive and intended only for Ubuntu hosts.

To review and run it on its own:

```bash
curl -fLO https://raw.githubusercontent.com/mordilloSan/linux-toolbox/main/ubuntu-cleanup.sh
less ubuntu-cleanup.sh
sudo bash ubuntu-cleanup.sh
```

## Local development

Run the local installer from the repository root:

```bash
./install.sh
```

Local runs use the sibling scripts in the checkout. Piped installs download child scripts from the entrypoint's configured remote source.

## Releases

The installer provides release targets without requiring a repository Makefile:

```bash
make start-dev  # shows the latest tag and asks for the version; or pass VERSION=v1.7.0
# Commit your changes, then:
make open-pr
make merge-release

# Show or upgrade the installed gh-release-flow:
make rf-version
make rf-upgrade
```

`make help` ends with a line that lists these targets, after the project's own `help` output when the Makefile has a `help` target. Plain `make` in a folder without a Makefile prints only that line. Other `make` runs are unchanged.

The targets and this `make` behaviour belong to gh-release-flow: the installer runs `gh release-flow setup-make`, and `make rf-upgrade` updates the extension and then refreshes them.

Open a new terminal after first installing the targets, or when the installer or `make rf-upgrade` says so. Release branches use the `dev/v*` naming convention. If a project Makefile already defines `start-dev`, `open-pr` or `merge-release`, make warns "overriding recipe" on every run there; delete those targets from the project Makefile.

Run `make check` for syntax and style checks, and `make test` for the isolated installer behavior tests. Pull requests run both targets, and a release is published only when the PR's Check workflow passed. Merging a release PR then creates the tag, publishes all scripts as release assets, and pins the entrypoint to that release.

## Security and privacy

No credentials, API keys, access tokens, private keys, or personal configuration are intentionally stored in this repository. Tracked content consists only of public project files.

Authentication is handled interactively by the installed CLIs. Their credentials remain in the current user's local configuration and are not copied into this repository. Never commit `.env` files, tokens, generated credentials, or machine-specific configuration.

## License

Licensed under the [MIT License](LICENSE).
