# Linux Toolbox

[![Check](https://github.com/mordilloSan/linux-toolbox/actions/workflows/check.yml/badge.svg)](https://github.com/mordilloSan/linux-toolbox/actions/workflows/check.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

An opinionated installer for turning a fresh Linux environment into a ready-to-use development workstation.

## What it installs

| Area | Tools |
| --- | --- |
| System | Git, GitHub CLI from GitHub's own package repository, Make, archive utilities, current CA certificates, and `awk` when missing. From GitHub's keyring only the key that signs the repository is installed, picked by the fingerprint GitHub publishes; when GitHub signs with a newer key, the step stops until this toolbox lists it |
| Runtimes | Latest Go with its editor and lint tools (gopls, Delve, impl, goplay, golangci-lint, deadcode, modernize, govulncheck), and latest Node.js LTS through NVM with `typescript-language-server` |
| Shell | ShellCheck, shfmt, jq, ripgrep, and actionlint, from their latest releases into `/usr/local/bin` for every user. Earlier versions put them, and Starship, in `~/.local/bin`; the installer removes those copies, which would otherwise run first |
| Prompt | The Starship prompt in bash; see [Prompt](#prompt), and [Shell setup](#shell-setup) for history |
| AI (optional) | Claude Code and/or Codex CLI, with Bubblewrap and socat for the agent sandbox (on Ubuntu 24.04 it also needs [an AppArmor profile](https://code.claude.com/docs/en/sandboxing#add-an-apparmor-profile-for-bubblewrap); the installer says so when it does), interface skills, `find-skills`, and selected Go skills for each selected agent. On apt and dnf systems Claude Code comes from Anthropic's signed package repository (the `latest` channel, or `stable` when `autoUpdatesChannel` is `stable` in `~/.claude/settings.json`), so system upgrades update it; a copy from the native installer is replaced. Other systems get the native installer. `context-handoff` is installed only with Codex. Claude Code also gets Anthropic's official `gopls-lsp` and `typescript-lsp` plugins (not pinned), which give it Go and TypeScript code intelligence, and the `superpowers`, `frontend-design` and `claude-code-setup` plugins from the same marketplace (not pinned either). The skills are pinned to reviewed commits. Claude Code also gets git guardrails (deny rules for the usual `git push`, `git tag` and `gh release create` commands, approval before `git commit` and `gh pr merge`, no Co-Authored-By trailers and no Claude Code footer on pull requests; other spellings such as `git -C dir push` are not matched), a hook that lints shell scripts and workflows after each edit, and `CLAUDE_CODE_TMPDIR` set to `~/.cache/claude-tmp` (unless you set it already), so its temporary files go to disk rather than to `/tmp`, which many systems keep in memory. |
| Releases | `gh-release-flow` and user-wide `make` targets |
| Desktop (optional) | Firefox, VS Code and Claude Desktop from their makers' apt repositories, LibreOffice, GNOME Software or Software Next in its place, BudsLink, upstream GNOME Shell, more GNOME extensions with their settings, the Adwaita look and a desktop cleanup; see [Desktop](#desktop) |

The installer supports x86-64 and ARM64 on Ubuntu, Debian, Fedora, and RHEL 8 or newer (and compatible) distributions using `apt` or `dnf`. It checks both the processor and the distribution before the menu, and stops on any other without changing anything, with the address to ask for it.

## Install

Run the complete installer as your regular user:

```bash
curl -fsSL https://setup.engmariz.com | bash
```

With `wget`:

```bash
wget -qO- https://setup.engmariz.com | bash
```

That address is the latest release's `install.sh`: every script the installer runs is inside it, so it downloads no other part of the toolbox. Piped into bash, it runs nothing until it has arrived whole, so a download cut off part-way changes nothing. The downloads its steps make use HTTPS only, redirects included.

The installer asks for `sudo` before making system changes. It first asks what the machine is:

```text
 [?] Environment
     Up/Down or 1/2 choose, Enter confirms
   > 1) Server   command-line tools
     2) Desktop  the same, plus desktop apps and GNOME setup
```

Desktop is suggested when the installer runs inside a graphical session, and Server otherwise (over SSH, for example). Server shows the items below. Desktop leaves out the Claude Code and Codex CLI items (AI setup applies to the Claude Code inside VS Code and Claude Desktop instead; see [Desktop](#desktop)) and adds the [desktop items](#desktop) after the others. Desktop needs `apt`: elsewhere the installer says so and shows the server items.

Then it asks how much of that environment to install:

```text
 [?] Server install
     Up/Down or 1/2 choose, Enter confirms
   > 1) Full     every suggested item, listed before it runs
     2) Partial  choose the items from the list
```

Full prints the list below and installs it without asking which items. On a server that is every suggested item: all but the Ubuntu cleanup, which needs Partial. On a desktop it is every item, including the ones that remove parts of the system (GNOME upstream, Updater cleanup, Desktop cleanup and the Ubuntu cleanup, which deletes all Snap data with no backup), so its row says so and the question starts on Partial. The one item it leaves out is the Yaru look, which is a matter of taste: only a tick in the Partial list takes it:

```text
 [?] Desktop install
     Up/Down or 1/2 choose, Enter confirms
     1) Full     every item, the ones that remove parts of the system too
   > 2) Partial  choose the items from the list
```

Partial shows the same list as a menu of what is already installed:

```text
 [?] Components to install or update
     Up/Down move, Space or number toggles, Enter installs
   > [x]  1) System packages: git, gh, make, tar             installed
     [x]  2) Go                                              go1.27.2
     [x]  3) Node.js LTS through nvm                         v24.21.0
     [x]  4) Shell tools: jq, ShellCheck, rg, shfmt          installed
     [x]  5) Prompt: Starship and history in bash            missing: starship
     [x]  6) GitHub release flow                             not installed
     [x]  7) Claude Code                                     2.1.296
     [x]  8) Codex CLI                                       not installed
     [x]  9) AI setup: skills, plugins, guidance, guardrails to update: skills, guidance
     [ ] 10) Git identity and GitHub sign-in                 Jane Doe, GitHub janedoe
     [ ] 11) Ubuntu cleanup: remove Snaps and all Snap data  Snap present
```

Components 1 to 9 start checked. Move with the arrow keys and toggle with Space, or press an item's number to toggle it (0 for item 10; later items by arrow keys and Space). Enter installs the checked items. A list longer than the terminal scrolls as you move: a line above and a line below count the items out of view, and Page Up, Page Down, Home and End move through it too.

Items 7 and 8 install or update only the agents. Item 9 sets up the agents that are installed: their skills, the Claude Code plugins, the guidance block and the Claude Code settings. Its state reads `current`, or `to update:` with the parts that are missing or differ from what this version installs; ticking it brings them up to date without reinstalling an agent. Skills are compared with their pinned commits, the guidance and settings with what the installer would write. Plugins are not pinned, so they count as current once installed. Claude Code counts as installed when the CLI, the VS Code extension or Claude Desktop has it; when one of the apps does, the state names them, for example `current (VS Code, Claude Desktop)`. The state is `no agent installed` when neither agent is present, and `unknown` when it could not be read. Git setup starts checked only when the Git name or email is missing or the GitHub CLI is not signed in; when checked, it runs both parts of [Git and GitHub setup](#git-and-github-setup) after the installs. The cleanup appears only on Ubuntu and starts unchecked. Without a terminal, the installer asks nothing and installs the suggested items of either environment, with Git setup unchecked: the items that remove parts of the system never run unasked.

Installed components are updated in place. Before a step replaces something you may have set up yourself, it asks first, and the default answer keeps what you have:

| Step | It asks before |
| --- | --- |
| System packages | Replacing a GitHub CLI package source that has different content |
| Go | Replacing another Go installation or a different `/etc/profile.d/go.sh` |
| Node.js | Installing next to a Node.js that nvm does not manage (one without `npx`, or older than 22.20, is not kept), or changing a custom nvm default |
| Release flow | Replacing a `~/.config/make/release-flow.mk` that has different content |
| Shell setup | Removing the lines nvm's installer added to `~/.bashrc`, which load nvm at every shell start |

A shell tool or a Starship that is already installed somewhere else, such as the `jq` in `/usr/bin` that Ubuntu Desktop comes with, is kept without a question, and no second copy is added in `/usr/local/bin`. A Snap copy does not count, and neither does the toolbox's own in `~/.local/bin` from earlier versions: those are replaced.

When you answer yes, a settings file is first copied beside itself as `NAME.bak`: the GitHub CLI package source, `/etc/profile.d/go.sh`, `release-flow.mk`, and `~/.bashrc`. Nothing reads these copies, and a later replacement of the same file overwrites its copy. A Go installation that is replaced is not copied.

To review the installer first, every script it runs included:

```bash
curl -fsSL https://setup.engmariz.com -o install.sh
less install.sh
bash install.sh
```

The Go step builds its tools from source with `go install`, as you, into Go's tools folder (`~/go/bin` unless you set `GOBIN` or `GOPATH`), the folder VS Code's Go extension uses too; the first run takes a few minutes. A tool that fails to build is reported with the command to retry, and the others still install.

## Automated Debian install

Each release also has an installer image for Debian testing with GNOME that asks only what is yours to answer: `linux-toolbox-debian-testing-amd64.iso`, with its SHA-256 checksum in `linux-toolbox-debian-testing-amd64.iso.sha256`. Write it to a USB stick (in GNOME Disks, **Restore Disk Image**), start the computer from it and choose **Install Tare**. Its menu has two more entries: **Install Tare in text mode**, the same install without the graphical installer, and **Rescue mode**, which installs nothing and opens a shell in a system that is on the disks. Debian's other entries are left out: the expert and automated installs and the high-contrast one are other installs than the one the answers are for, and the one with speech synthesis is for someone who needs the Orca screen reader, which this install leaves out. It is the netinst image of Debian's stable release, checked against Debian's signed checksums, with the answers, `debian-hooks.sh`, `debian-late.sh` and the release's `install.sh` inside, built by [`installers/build-debian-iso.sh`](installers/build-debian-iso.sh). The installer is the stable release's, which Debian releases as one tested piece, and its banner names that release; what it installs is testing, from the image itself: in place of the stable release's packages, the image has every package of the install, testing's base system, GNOME, what the toolbox installs and what the installer adds for each of its languages (some 2,150 packages; Firefox, its language packs and `gh` from Mozilla's and GitHub's own repositories, with those repositories' package lists), with a package index of its own. An install in any of the installer's languages so has its fonts, input methods, spelling dictionaries and the translations of LibreOffice and Firefox from the image. Three things are left out of the languages for the image to stay under the 2 GiB a GitHub release takes: the extra weights of the Noto fonts, LibreOffice's help in other languages than English (its Help menu opens the help on the web) and GIMP's manual, which one language's packages recommend. It installs from the image alone, the same system with a network and without one: Debian's mirror is not used during the install, so nothing comes in a newer version than the image's own. Where the computer has a network card and no cable with a link, the installer first asks whether to set up a network at all (**Set up a network**, or **Go on without a network**), in place of going straight to its list of Wi-Fi networks; with a cable connected it sets the network up by itself and asks nothing. The image's index is not signed (Debian's own, for testing, stops being valid a week after it is made), and the new system trusts the image only during the install: the image's line in the package sources is turned off at the end, and the mirror is the source from then on. The image also has the toolbox's own small downloads, made when it is built: the shell tools, the prompt and GNOME's extensions, some 20 MB, in the releases that were the latest then. An install takes those from the image and not from the network; anything that is not there, such as an extension for a newer GNOME Shell than the image was built for, it downloads as ever. The build stops if the installer's kernel and the kernel module packages on the image are not of one version, the fault that makes an installer stop at "No kernel modules were found". The graphical installer shows in GNOME's font, Adwaita Sans, and in dark colours with a brass accent, under the banner of Tare (the image's name, with its mark in [`installers/tare-logo.svg`](installers/tare-logo.svg)), in place of Debian's DejaVu Sans on beige: the image's graphical installer gets the font ([`installers/AdwaitaSans-Regular.ttf`](installers/AdwaitaSans-Regular.ttf), from GNOME's adwaita-fonts 51.0), a fontconfig rule that puts it in front of the installer's own ([`installers/debian-installer-fonts.conf`](installers/debian-installer-fonts.conf)), and the colours added to the installer's GTK settings ([`installers/debian-installer-gtkrc`](installers/debian-installer-gtkrc)). Debian's own dark theme is not used: it is its high-contrast one, with large print, and it installs the MATE desktop. The boot menu and the installer take the screen's own resolution in place of Debian's 800 by 600: with UEFI, full HD where the screen has it (a 4K screen does, and the print stays readable) and else the screen's own, with a menu background of that size ([`installers/tare-menu.png`](installers/tare-menu.png)) that is cut to the screen and not stretched; with a BIOS, 1024 by 768 for the installer. The system it installs starts under Tare's mark ([`installers/tare-boot.png`](installers/tare-boot.png)): `debian-late.sh` makes a Plymouth theme of it, `tare`, which is Plymouth's spinner with the mark in brass, at the foot of the screen under the maker's logo, or in the middle where the firmware has no logo (a virtual machine, a BIOS), and the toolbox's boot screen item sets it. Debian's signed boot loader and kernel are left as they are, so it starts with Secure Boot on.

The image's packages are testing's on the day it was built: the new system takes the newer ones from the mirror once it is running, with GNOME Software's updates, as Ubuntu's does after its image. The answers also work without the image, from the network, with Debian's own netinst image for testing (its stable image would install the stable base system from itself first): press `e` (UEFI) or `Tab` (BIOS) at **Graphical install** and add to the kernel line:

```text
auto=true priority=high domain=lan url=https://github.com/mordilloSan/linux-toolbox/releases/latest/download/debian-preseed.cfg
```

`domain=lan` answers the network domain, which the installer asks before it has downloaded the answers; the image's answers are read before the network starts and say it themselves. Either way the installer asks for the language, the country, the keyboard, the time zone where the country has several, the host name, your name, user name and password, and how to partition the disk. Everything else is answered by [`installers/debian-preseed.cfg`](installers/debian-preseed.cfg):

| | |
|---|---|
| Formats | Where the language has no locale for the country (English in Portugal), the language's main locale (`en_US`), with the country's dates, numbers, currency, paper size and units (`pt_PT`); the installer does not ask which locale |
| Time | The country's time zone, clock from the network |
| Package sources | During the install, the toolbox's image alone; afterwards Debian's mirror (`deb.debian.org`), with security updates, updates and firmware. With Debian's own image, the mirror throughout |
| Accounts | No root password: your user gets `sudo` |
| Software | The GNOME desktop without the apps below, and Debian's standard tools, upgraded during the install; no popularity contest |

Three files do the rest, from the image or downloaded from beside the answers: [`installers/debian-hooks.sh`](installers/debian-hooks.sh) runs inside the installer, and [`installers/debian-late.sh`](installers/debian-late.sh) and the release's `install.sh` in the new system.

Debian's GNOME comes with apps that the toolbox leaves out: Evolution, Contacts, Calendar, the Help app and its documents, the Orca screen reader, Weather, Maps, Clocks, Characters, the GNOME Tour, GNOME Tweaks, Firefox ESR and GNOME Web, in whose place the toolbox installs Mozilla's Firefox, and Alacritty, a second terminal beside GNOME's Ptyxis. Connections stays, and so does Tecla, the on-screen keyboard, which GNOME Shell depends on. They are parts of the `gnome-core` package, so the installer does not install it, nor `gnome`: before it installs the software, it gets the list of everything the two ask for today, without those apps, and installs that. The color emoji font and Geoclue (location for the automatic time zone and Night Light), which only those apps bring, are on the list. Until the end of the install an apt pin (`/etc/apt/preferences.d/linux-toolbox-installer.pref`) keeps the apps from coming with another package, along with every other terminal and graphical browser, which a package that recommends any one would otherwise bring before Ptyxis and Firefox are there; afterwards you can install any of them. apt tries the list first: when it cannot install it (a package Debian has renamed, or one that now needs an app left out), the installer installs all of GNOME instead, and `debian-late.sh` removes the apps at the end, marking the rest of what `gnome-core` brought as installed on purpose so that apt's autoremove keeps GNOME.

At the end, `debian-late.sh` sets the formats above, for a country with several languages from its main one (Dutch for Belgium). It also turns NumLock on, which GNOME starts with off: for every user as a default (`/etc/dconf/db/linux_toolbox.d/10-numlock`), so GNOME still remembers the state you leave it in, and at the login screen (`/usr/share/gdm/dconf/95-linux-toolbox`). Text consoles and the prompt for a disk's password keep the state the computer starts with. It also sets power defaults the same way (`/etc/dconf/db/linux_toolbox.d/20-power`): the screen blanks after 15 minutes idle instead of GNOME's 5, and the computer does not suspend by itself while plugged in, at the login screen too; on battery it still suspends after 15 minutes. A setting you change in Settings wins. Only an install from the image does this; `install.sh` run by hand leaves NumLock and power settings alone.

Then it runs the toolbox, from the release's `install.sh` beside it, as its [image part](#options): the system's packages and files, and the desktop's settings as the defaults of every user, so that the first login finds the desktop ready and has nothing to run. It takes these items: system packages, shell tools, the prompt, Firefox, LibreOffice, GNOME Software, upstream GNOME Shell, the GNOME extensions, the GNOME look and the boot screen. The run is logged to `/var/log/linux-toolbox/system.log`, and each step is named under the installer's progress bar ("Setting up the desktop: Firefox (4 of 10)..."), from a text of the toolbox's own that `debian-hooks.sh` gives the installer as it starts. So is the text shown while the packages are chosen, "Choosing the desktop's packages...". An installer that does not take them shows its own "Running the desktop setup: Firefox (4 of 10)..." and "Running desktop-packages...". The bar moves with the steps: the installer's last stage has one bar for all its parts, so while the toolbox runs the bar is the toolbox's, from nothing to full, and the installer gets its own back after.

What a login would have set up for one account is there for every account:

| | |
|---|---|
| GNOME extensions, launchers, icons | In `/usr/local/share`, where GNOME looks before `/usr/share`. Extension Manager updates an extension by installing a newer copy in your home folder |
| GNOME settings | In a dconf database of the system, `/etc/dconf/db/linux_toolbox.d/00-defaults`, which `/etc/dconf/profile/user` names after your own: the dock, the enabled extensions and their settings, the window buttons, Super+D. A setting you change is yours and wins; `dconf reset` gives the default back |
| GTK 3 light/dark and accent | The theme service in `/etc/systemd/user`, enabled for every user and not for the login screen, and the accent's rules in `/usr/local/share/linux-toolbox`; each user's service writes their own files for GTK 3 |
| Shell and prompt | `/etc/linux-toolbox/bashrc`, read from `/etc/bash.bashrc`, and Starship's settings in `/etc/linux-toolbox/starship.toml`. Your `~/.bashrc` is read after it and wins: Debian's own sets a shorter history |

VS Code and Claude Desktop are offered and not installed: before the toolbox runs, `debian-late.sh` adds each maker's signing key (Microsoft's checked against its fingerprint) and apt source, in the files the toolbox's own items write, and an app catalogue for each in the system's (`/var/lib/swcatalog/xml/packages.microsoft.com.xml` and `downloads.claude.ai.xml`), because neither repository has one and Software lists no app without it. Each catalogue's origin is its repository's address, which Software shows as the app's source; its texts are the package's own (VS Code's description and AppStream file, Claude Desktop's description and launcher), and its icon is the package's, in `/var/lib/swcatalog/icons/<origin>/128x128`. Reviews come from GNOME's review server (ODRS), by app ID, as for any app. Install either from Software, with `apt install code` or `apt install claude-desktop`, or with the toolbox's own item, which adds the Claude Code extension to VS Code. An app whose key cannot be downloaded is left out, and the install goes on.

Left out of those items, because it belongs to one account: a Flathub remote of your own (the system-wide one is there). The spacing of the window buttons, which GTK 4 reads only from `~/.config/gtk-4.0/gtk.css`, goes into `/etc/skel` for new accounts and into the home of each account that is there already and has no `gtk.css` of its own. The image takes no other item: Go, Node.js, the AI setup, the release flow, Git identity and GitHub sign-in, the system upgrade (the installer upgrades as it installs), Claude Desktop and BudsLink wait for a run of `install.sh` by hand, which adds what was left out too.

Nothing is left for the first start. Software Next is not installed: it needs the network, and Flatpak cannot set up the sandbox it needs inside the installer. GNOME Software is the app store, and `install.sh` offers Software Next in its place afterwards.

## Desktop

Choosing Desktop adds these items to the menu, after Git setup and before the Ubuntu cleanup. They run as you (GNOME settings belong to each user) through `install-desktop.sh`, which uses `sudo` for system changes. They were made on Ubuntu 26.10 with GNOME; on Debian, the parts that are Ubuntu's own look (its logo on the dock, Yaru icons, the orange accent, its wallpaper) are left out, and the GNOME items do nothing without GNOME Shell. The Yaru look item brings the icons and the accent to Debian and Fedora for whoever ticks it; Ubuntu has them already, so the menu does not list it there. Every other desktop item needs `apt`: on Fedora, choosing Desktop shows the server items with the Yaru look after them. The Updater cleanup and the Desktop cleanup remove what Ubuntu adds to a desktop, so the menu lists them on Ubuntu alone (`ID=ubuntu` in `/etc/os-release`, as for the Ubuntu cleanup); run by name on another distribution, `install-desktop.sh` reports their state as `Ubuntu only` and changes nothing. The Boot screen sets up on Debian what Ubuntu and Fedora start with, so the menu lists it on Debian alone (`ID=debian`); elsewhere its state reads `Debian only`.

| Item | What it does | Starts |
| --- | --- | --- |
| System upgrade | `apt upgrade`, then `autoremove --purge` and `autoclean`. Runs before every other step. Also adds `libssl3t64` where the release has a newer OpenSSL, for programs built against OpenSSL 3. Every apt update the toolbox runs first comments out an installation disc (`deb cdrom:`) left in apt's sources, which fails the update when the disc is not inserted; the Debian installer switches it off itself, but a repository editor such as GNOME Software's Software Repositories can switch it back on | checked |
| Firefox | Firefox from Mozilla's apt repository, its key checked against Mozilla's fingerprint, preferred over Ubuntu's Snap-installer package, with Mozilla's language pack when the system's language is not US English. When apt has no Firefox from Mozilla (its repository out of reach), the step stops before installing anything, rather than fall back to the Snap installer. Copies the Snap profile (bookmarks, passwords, add-ons) to `~/.mozilla/firefox` when there is no profile there; when the Snap's Firefox is still open, the step asks before it closes it. Removes Firefox ESR (Debian's own browser), so that the menu has one Firefox, and puts Firefox in its place in the dock | checked |
| VS Code | VS Code from Microsoft's apt repository, its key checked against Microsoft's fingerprint, with the Claude Code extension (`anthropic.claude-code`; one already installed is left to VS Code's own updates) | checked |
| Claude Desktop | Claude Desktop from Anthropic's apt repository | checked |
| LibreOffice | LibreOffice Writer, Calc and Impress as `.deb` packages from the distribution, which updates them with the rest of the system, with the language pack for the system's language (the region's, such as `libreoffice-l10n-pt-br`, where there is one) and, on GNOME, `libreoffice-gnome` for the GTK look and GNOME's network places, and GNOME's Document Scanner (`simple-scan`), which scans pages into a PDF. On GNOME, the dock gets the LibreOffice Start Center, one launcher for the whole suite, in place of the Writer that Ubuntu pins, with the toolbox's own icon (a launcher and an icon in your `~/.local/share`). Its state names any of the three that is missing, for example `26.8.2.2, no impress` | checked |
| Software Next | Software Next (`org.gnome.Software`), GNOME Software built as a Flatpak, from [FlatPark](https://flatpark.org), installed for every user in place of the GNOME Software `.deb` packages. It installs apt updates through PackageKit and firmware through fwupd, as the `.deb` did. The step adds Flatpak, Flathub and FlatPark where they are missing. It installs `packagekit` and marks it, `flatpak` and `fwupd` as installed by hand, since autoremove would take them once the `.deb`s are gone. Then it installs Software Next, and only after that purges `gnome-software`, its data and its plugins, and pins them below zero in `/etc/apt/preferences.d/linux-toolbox-no-gnome-software.pref` (delete it to allow them again). On Debian the purge takes the `gnome-core` metapackage with it; everything `gnome-core` installed is marked as installed by hand first, so it stays, but new GNOME parts that a later Debian release adds to `gnome-core` no longer arrive by themselves. Software Next is a development build of GNOME Software from a third-party repository, with access to PackageKit, Flatpak's system helper and a read-only view of the system. It starts its background update checks for each user once that user has opened it. While a `.deb` is left, its state reads `51.1…, GNOME Software .debs left` | unchecked |
| GNOME Software | GNOME Software, the app store, with its plugins for apt packages and Flatpak, and the [Flathub](https://flathub.org) and [FlatPark](https://flatpark.org) repositories added for every user (system-wide remotes), so their apps install for everyone on the machine. Flathub for one account alone (`flatpak remote-add --user`) is not added: the system-wide remote is what Software installs from, and an account that wants apps of its own adds it itself. With Software Next in place of GNOME Software, the item leaves the `.deb`s out and keeps the remotes, the update settings and the icon conversion for it; its state then starts `Software Next`. On Ubuntu it takes the place of the App Center, a Snap that the Ubuntu cleanup removes. It is the updater, as on Fedora: it downloads apt updates in the background and installs them at a restart ("Restart & Update", or "Install pending software updates" when you power off); Flatpak apps update while you work. unattended-upgrades keeps the distribution's settings, which install its security fixes in the background, so those do not wait for a restart; one for the kernel or a core library takes effect at the next one. The step removes the files earlier versions of the toolbox wrote to change those settings (more origins to install from, and one that switched it off). While any is left, its state reads `50.3, earlier update settings left`. Debian's app catalogue ships its icons in JPEG XL, which GTK 4.24 does not draw as app icons, so GNOME Software showed most apps without one: the step installs `libjxl-tools` and an apt hook (`/etc/apt/apt.conf.d/60linux-toolbox-png-catalog-icons`, running `/usr/local/libexec/linux-toolbox/png-catalog-icons`) that converts them to PNG after each update. The step first draws a small JPEG XL icon in your session, as GNOME Software does; once GTK draws it, the step removes the hook and its script instead, and its state reads `icon conversion no longer needed` until it has. Without a desktop session (over SSH) it cannot check, and keeps the conversion | checked |
| BudsLink | [BudsLink](https://maniacx.github.io/BudsLink/), a Flatpak app from Flathub installed for every user: the battery of Bluetooth earbuds and their case, noise cancelling and ambient sound, and the other controls the earbuds have (AirPods, Sony, Galaxy Buds, Pixel Buds, Nothing, Bose and more). It is by the maker of the Bluetooth Battery Meter extension. Adds Flatpak, Flathub and FlatPark itself where the GNOME Software item has not; GNOME Software then updates it with the other Flatpak apps. A copy already installed, for the system or for you, is left as it is | checked |
| GNOME upstream | Dhruva, the dock, and AppIndicator from extensions.gnome.org, Extension Manager, and the GNOME session as the default. Dhruva gets three fixes that wait in its pull requests ([Empty Trash in the Recycle Bin's menu](https://github.com/NarkAgni/dhruva/pull/171), [sharp icons under hover zoom](https://github.com/NarkAgni/dhruva/pull/173), [scroll volume on the Music Pill](https://github.com/NarkAgni/dhruva/pull/174)); a fix that a release of Dhruva already has is passed over, and one that no longer fits is left out with a notice. An update of Dhruva writes over them: the step's state then reads `upstream, 3 Dhruva fixes to apply`, and running the step again puts them back. Then removes Ubuntu's Shell extensions and the Ubuntu session, with the `ubuntu-desktop` metapackages they take along; the packages those installed are marked as installed by hand first, so a later `apt autoremove` keeps the desktop. Last, it clears what the Ubuntu session leaves behind: the Ubuntu installer's setting that switches off Super+Up and Super+Down (maximize and restore; a file in `/usr/share/glib-2.0/schemas` that no package owns), GNOME's own tiling, which Ubuntu's Tiling Assistant leaves switched off (Super+Left, Super+Right and dragging a window to a screen edge; restored once, so tiling you switch off yourself later stays off), extensions that are no longer installed in GNOME Shell's lists of enabled and disabled extensions, the settings such extensions left in dconf (a folder under `/org/gnome/shell/extensions/` that the schema of no installed extension names), and `ubuntu` as the name of the default session. Log out and back in afterwards | unchecked |
| GNOME extensions | Bluetooth Battery Meter, Hide Top Bar, No overview at start-up and Vitals from extensions.gnome.org (Extension Manager updates them). All but Vitals are turned on; Vitals is installed off, until you turn it on in Extension Manager. Then applies the toolbox's settings for these and for Dhruva and AppIndicator: a dock on every monitor in Dhruva's macOS style, with blur, icons that grow under the pointer, hiding when a window needs the room, its media controls, a top bar that stays hidden until the pointer reaches the top of the screen, a login that lands on the desktop instead of the overview, tray icons set close together, and battery levels as text. On Ubuntu, the dock's Show Apps button gets the Ubuntu logo in orange (an icon in your `~/.local/share/icons`); elsewhere it keeps Dhruva's own icon. Dhruva's settings come from `desktop/dhruva_config.json`, the file its own Export button writes. Settings that belong to one machine, such as Bluetooth Battery Meter's paired devices, are left alone. Without the GNOME upstream item, the dock settings wait for Dhruva and Ubuntu Dock keeps its own. Its state reads `installed`, how many extensions are left to install, or `settings differ` when one of the settings was changed since. Log out and back in to start extensions it just installed | checked |
| GNOME look | Adwaita in every app (installs Adwaita-dark for GTK 3 apps, from gnome-themes-extra, and a user service switches them between Adwaita and Adwaita-dark with the light/dark style and gives them GNOME's accent colour, which GTK 3's Adwaita, always blue, does not follow by itself), minimize and maximize buttons, Super+D to hide every window and show the desktop, and Firefox, Claude and VS Code pinned to the dock. On Ubuntu also Yaru icons, the orange accent and Ubuntu's wallpaper; another distribution keeps its own icons and accent. Yaru's GTK theme, Shell theme and sounds stay installed and installable: the step deletes `/etc/apt/preferences.d/linux-toolbox-no-yaru.pref`, with which earlier versions blocked them. For the accent, the step reads Adwaita's style sheets out of the installed GTK 3 and writes the rules that carry its blue, with the accent in its place, into `~/.local/share/linux-toolbox`. When the accent is another than blue, the service writes the colour into `~/.config/gtk-3.0/linux-toolbox-accent.css` and adds one line that asks for it at the top of your `~/.config/gtk-3.0/gtk.css`. A GTK 3 app takes the colour when it starts, and one in a Flatpak sandbox, which does not read those files, keeps its blue | checked |
| Yaru look | Not on Ubuntu. Ubuntu's look on Debian and Fedora, from the distribution's own Yaru packages: the icons, the GTK theme, the Shell theme and the sounds (`yaru-theme-icon`, `yaru-theme-gtk`, `yaru-theme-gnome-shell` and `yaru-theme-sound` on Debian; `yaru-icon-theme`, `yaru-gtk3-theme`, `yaru-gtk4-theme`, `gnome-shell-theme-yaru` and `yaru-sound-theme` on Fedora, where the Shell theme brings GNOME's User Themes extension, left off). It sets the icons (`Yaru-dark`) and the orange accent for your account. The GTK theme, the Shell theme and the sounds are installed and not set, as on Ubuntu, where the GNOME look keeps Adwaita: choose them in GNOME Tweaks if you want them (an install from the Debian installer image leaves Tweaks out: `sudo apt install gnome-tweaks`). No install takes it by itself: it starts unchecked in every scope, a full install included, so the Debian installer image never applies it. Its state reads `not installed`, `3 to install` (or as many as are missing), `installed, not applied` or `applied` | unchecked |
| Boot screen | Debian only. The maker's logo from the firmware while the system starts, with a spinner below it, in place of the kernel's messages: Plymouth's `bgrt` theme, from `plymouth-themes`, set with `plymouth-set-default-theme -R`, which rebuilds the initramfs. Then hides the GRUB menu, which Debian shows for 5 seconds at every start: `/etc/default/grub.d/linux-toolbox-boot.cfg` sets a one-second hidden menu (press Esc in that second to see it; GRUB looks for the key only while it waits) adds `quiet splash loglevel=3` to the kernel options, each only where it is missing, and sets an empty `GRUB_BACKGROUND` unless you set a picture yourself, so that Debian's blue wallpaper does not fill the screen between the hidden menu and the logo; then it runs `update-grub`. `loglevel=3` keeps the firmware's ACPI complaints off the screen should the logo not start. Delete the file and run `sudo update-grub` to have the menu back. With another boot loader than GRUB only the logo is set, and `splash` goes in its kernel options by hand. Its state reads `logo, menu hidden` when both are done, `no logo` or `menu shown` for what is left, and `no GRUB` without GRUB. With `bgrt`, Debian adds its own logo at the foot of the screen; installed from the Tare image, the theme is that image's `tare`, with Tare's mark there. Another system on another disk starts from the firmware's boot menu | checked |
| Updater cleanup | Ubuntu only. Removes Ubuntu's updaters, `update-manager`, `update-notifier` and `ubuntu-release-upgrader-gtk`, then `autoremove --purge`; GNOME Software shows the updates instead. Only when GNOME Software is installed: otherwise the updaters stay, and the state reads `kept: no GNOME Software`. `sudo do-release-upgrade` still upgrades the release | unchecked |
| Desktop cleanup | Ubuntu only. Removes whoopsie, ubuntu-insights, apport, kdump-tools and other crash-dump tools, the Help app and its manuals, `spice-vdagent` (not on a virtual machine), cloud-init (only when it found no datasource, or is switched off, as Ubuntu's desktop installer leaves it after the first boot), Ubuntu's driver tool `ubuntu-drivers-common` (only when `ubuntu-drivers list` has no driver for this hardware and Software & Updates is not installed; with NVIDIA graphics it stays) and the Chinese input methods Ubuntu comes with (`ibus-table` and its Cangjie tables, Pinyin, Chewing; kept when the system's language is Chinese or one of them is among your input sources), then `autoremove --purge` | unchecked |

The installer runs in this order: the Ubuntu cleanup, when it is ticked, so that nothing later upgrades a Snap or installs beside one; then the key and apt repository of every ticked item that has one (GitHub CLI, Claude Code, Mozilla, VS Code, Claude Desktop); then one update of apt's package lists, which the system upgrade starts with; then each item, none of which updates the lists again. Run on its own, `install-desktop.sh` adds the repositories of all its steps before its first update too.

The desktop apps run before the AI setup, so it finds the Claude Code extension the VS Code item just installed. The extension and Claude Desktop's Code tab each run their own copy of Claude Code, and both read `~/.claude`: the AI setup's skills, plugins, `CLAUDE.md` guidance and `settings.json` guardrails apply to both. Without the Claude Code CLI, the setup installs the plugins with the newest of those copies, found afresh on each run since its folder names its version. Claude Desktop's chat does not read `~/.claude`: its skills are added in your Claude account, and its MCP servers in `~/.config/Claude/claude_desktop_config.json`.

An apt source for Mozilla, VS Code or Claude Desktop that another file already holds (Mozilla's own instructions write `mozilla.list`) is kept, and no second one is added: apt warns about a repository listed twice, and refuses to read its sources when the two name different keys.

Removed packages are pinned in `/etc/apt/preferences.d/linux-toolbox-*.pref` so that no other package brings them back; delete a file to allow its packages again. A `~/.config/gtk-4.0/gtk.css` of your own is replaced only after you agree, and kept as `gtk.css.bak`.

The menu shows each item's state: for example `Snap` or `Mozilla 146.0` for Firefox, `Ubuntu session` or `upstream` for GNOME, and how many packages are left to upgrade or remove. The Ubuntu cleanup runs first, so with the Firefox item ticked the installer copies Firefox's Snap profile before it. Without the Firefox item, the cleanup asks before deleting a profile that has not been copied, and is skipped if you say no.

Run single steps without the menu, or print their states:

```bash
./desktop/install-desktop.sh --status
./desktop/install-desktop.sh firefox vscode
```

## Shell setup

Every run ends by writing one file, `~/.config/linux-toolbox/bashrc`, that one line in `~/.bashrc` loads; put your own settings below that line, so they win. The file is the installer's and is replaced on every run. Open a new terminal after the first run. It holds:

- **PATH**, for every shell that reads `~/.bashrc`: `~/.local/bin` (where Claude Code's own installer puts `claude`), Go and the programs `go install` builds, and Node.js.
- **History**, in shells you type in: 50,000 lines in memory and 10,000 on disk, with their times. Each command is saved as it ends, and an open shell reads other shells' commands at its next start.
- **The Starship prompt**, once [item 5](#prompt) has installed it.

Node.js comes from `~/.nvm/versions/node/current`, a link to the version nvm's default names. nvm itself loads the first time you type `nvm` in a shell, not at every start, and after a command that can change the default (`nvm alias`, `nvm unalias`, `nvm install`, `nvm uninstall`) it moves the link, so the default applies at once to every shell and editor:

```bash
nvm alias default 24   # every shell, including those already open
nvm use 24             # this shell only
```

nvm's installer adds lines to `~/.bashrc` that load nvm in full at every start, which delays each new terminal; the installer no longer lets it add them, and asks before removing ones that are there.

Known limits: nvm's tab completion is not loaded in bash. A `GOBIN` set only with `go env -w` is not on PATH.

## Prompt

Item 5 installs [Starship](https://starship.rs) in `/usr/local/bin` from its latest release, checked against the checksum published with it, and writes `~/.config/linux-toolbox/starship.toml`, replaced on every run of the item: the prompt shows your user name everywhere, not only over SSH, and the path from your home folder. The toolbox's `bashrc` starts Starship once that file is there. Your own `~/.config/starship.toml` replaces the toolbox's prompt settings.

## Options

The installer takes no options of its own; `bash install.sh --help` lists the environment variables below, and any other option is refused before anything runs.

Skip the linux-toolbox guidance block in `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`, and its permission rules and hooks in `~/.claude/settings.json`:

```bash
LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE=1 bash install.sh
```

Without this option, each run adds back those git rules if you removed them.

Skip the menu and the installer's own questions (sudo may still ask for your password; with no terminal it needs passwordless or recently cached sudo). This installs or updates components 1 to 9, keeps anything you set up yourself, and skips Git setup and the Ubuntu cleanup:

```bash
LINUX_TOOLBOX_NONINTERACTIVE=1 bash install.sh
```

Choose the environment without being asked. Without a terminal, or with `LINUX_TOOLBOX_NONINTERACTIVE=1`, the environment is `server` unless this says otherwise:

```bash
LINUX_TOOLBOX_ENVIRONMENT=desktop bash install.sh
```

Choose the scope without being asked. `full` with no menu takes every item, the ones that remove parts of the system too, as a full install does when you choose it. Neither takes the Yaru look, which needs a tick in the Partial list:

```bash
LINUX_TOOLBOX_NONINTERACTIVE=1 LINUX_TOOLBOX_ENVIRONMENT=desktop LINUX_TOOLBOX_SCOPE=full bash install.sh
```

Run one part of the setup, with no menu and no questions. The **system** part installs the packages and writes the system files: it runs as root, needs no desktop session, and is what an OS installer can run as its last step. The **user** part sets up your settings, launchers, GNOME extensions and the tools in your home folder: it runs as you, never uses sudo, and is what your first login can run. Together they do what one run of the installer does, except Git identity and GitHub sign-in, which ask questions and wait for a run by hand; the release flow, which installs with your GitHub sign-in, waits for it too:

```bash
sudo LINUX_TOOLBOX_PART=system LINUX_TOOLBOX_ENVIRONMENT=desktop LINUX_TOOLBOX_SCOPE=full bash install.sh
LINUX_TOOLBOX_PART=user LINUX_TOOLBOX_ENVIRONMENT=desktop LINUX_TOOLBOX_SCOPE=full bash install.sh
```

The AI agents (Claude Code and Codex CLI, on a server) install in a run of every part only.

The **image** part is for an OS installer's image, where nobody has logged in yet: as root, it does the system part and, in place of the user part, sets up the same desktop as the defaults of every user (see [Automated Debian install](#automated-debian-install) for where they go). Go's tools, Node.js, the release flow and the AI setup belong to one account, so it has none of them. `LINUX_TOOLBOX_ITEMS` names the items to take, by key and with no menu, in any part; a name that is no item of the run stops it:

```bash
sudo LINUX_TOOLBOX_PART=image LINUX_TOOLBOX_ENVIRONMENT=desktop LINUX_TOOLBOX_ITEMS='packages shell prompt firefox gnome extensions look' bash install.sh
```

The keys are `packages go node shell prompt release claude codex aisetup git cleanup`, and on a desktop `upgrade firefox vscode claude-desktop libreoffice software-next software budslink gnome extensions look yaru boot updaters debloat`.

Install the AI tools for a single agent directly (Node.js and jq must already be installed, for example by components 3 and 4):

```bash
./common/install-ai-tools.sh claude
./common/install-ai-tools.sh codex
```

Add `--cli` to install only the agent, `--setup` to set up an agent that is already installed, or `--status` to print the setup state that the menu shows without changing anything:

```bash
./common/install-ai-tools.sh --status
./common/install-ai-tools.sh --setup claude
```

## Git and GitHub setup

Configure both Git identity and GitHub authentication:

```bash
./common/setup-git.sh
```

Configure them separately:

```bash
./common/setup-git.sh identity
./common/setup-git.sh github
```

Existing Git name and email values are kept when you press Enter. GitHub CLI authenticates over HTTPS and becomes Git's credential helper.

## Ubuntu cleanup

Tick the Ubuntu cleanup item in the installer menu to run the cleanup. It runs before every other item. It removes Snap applications together with every user's Snap app data, with no backup: on Ubuntu Desktop that includes the Firefox and Thunderbird profiles, so back them up first. It also blocks `snapd` from being reinstalled, disables Ubuntu MOTD news, and purges `apport` (crash reporter), `multipath-tools` (SAN-only, spams the journal), `kdump-tools` (reserves crashkernel RAM) and `landscape-common` (the login sysinfo block; kept on hosts managed by Landscape). Tools that exist only as Snaps, for example a Snap Go or Node.js, are removed too, so keep their menu items checked to get the installer's own copies. On bare-metal installs where cloud-init has no datasource it also disables cloud-init (`/etc/cloud/cloud-init.disabled`); cloud, Proxmox and WSL hosts are left alone. This is destructive and intended only for Ubuntu hosts.

To review and run it on its own, download `lib.sh` with it. The script reads it from its own folder:

```bash
curl -fLO https://raw.githubusercontent.com/mordilloSan/linux-toolbox/main/server/ubuntu-cleanup.sh
curl -fLO https://raw.githubusercontent.com/mordilloSan/linux-toolbox/main/common/lib.sh
less ubuntu-cleanup.sh lib.sh
sudo bash ubuntu-cleanup.sh
```

## Local development

Run the local installer from the repository root:

```bash
./install.sh
```

Local runs use the scripts in the checkout, which sit in three folders beside `install.sh`:

| Folder | Holds |
| --- | --- |
| `common/` | `lib.sh` and the scripts both environments run: system packages, Go, Node.js, shell tools, the prompt, release flow, AI tools, the shell setup and Git setup |
| `desktop/` | `install-desktop.sh`, the desktop items |
| `server/` | `ubuntu-cleanup.sh`, offered on any Ubuntu, a desktop included |

A release is one file. `make bundle` builds it as `dist/install.sh`: the checkout's `install.sh` with the files of those three folders inside it, which it runs in place of any beside it. The checkout's `install.sh` is not an installer on its own: without the folders beside it, it stops and names the address above.

`make setup` installs what the next three targets need, with apt: xorriso and the other tools the image is built with, and QEMU with OVMF and `qemu-img` to start it. `make iso` runs `make check` and the installer image's tests (`make test-iso`), then builds that file and the installer image from it, as a release does: `dist/linux-toolbox-debian-testing-amd64.iso` and its checksum beside it. It needs curl, gpg, xorriso, cpio, jq, apt-get and apt-ftparchive (`apt-utils`) and Debian's archive keyring (`debian-archive-keyring`; `LINUX_TOOLBOX_DEBIAN_KEYRING=FILE` names another), and downloads Debian's stable netinst image, testing's packages for the image (about 1.5 GB, with apt's own checks against Debian's signed index) and the toolbox's own small downloads for the image (the shell tools, the prompt and GNOME's extensions, some 20 MB; `GH_TOKEN` raises GitHub's limit on asking for the tools' latest releases); `LINUX_TOOLBOX_NETINST=FILE make iso` takes an image already downloaded, which must still match Debian's signed checksums. `make iso` keeps the two large downloads in `dist/cache` from one build to the next (`LINUX_TOOLBOX_CACHE=DIR`, for the script on its own; a release's build has no such folder): the netinst image and the packages. A build takes from there what still matches Debian's signed checksums, of the image and of each package, downloads only the rest, and leaves in the folder what it used, so the image is the one a build without the folder makes; `make iso CACHE=` downloads everything again. The build ends with a report of what takes the image's room, also in `dist/linux-toolbox-debian-testing-amd64.sizes.txt`: its parts, and its 30 largest packages, each with the packages on the image that depend on it or recommend it.

`make boot-test` starts that image in a virtual machine with no disk and no network, with UEFI and with a BIOS ([`installers/boot-test.sh`](installers/boot-test.sh)): it waits for the boot menu, presses Enter on **Install Tare**, waits for the installer's first screen, and checks both for the resolution the image asks for, Tare's brass and the dark ground. The pictures of the four screens go to `dist/boot-test`. It needs `qemu-system-x86_64` and OVMF (the `qemu-system-x86` and `ovmf` packages), and `netpbm` for the pictures as PNG; with `/dev/kvm` it takes a minute or two, and `make boot-test FIRMWARE=bios` tries the one firmware, which is the quicker of the two. It installs nothing: `make install-test`, below, does. The **Image** workflow does both on GitHub for a branch, run by hand from the Actions tab, and keeps the pictures, the report and the image as the run's artifacts; a release starts its image the same way, and publishes it with a warning when the screens do not show.

`make install-test` installs that image in a virtual machine with nobody at it, and then starts the system it made ([`installers/install-test.sh`](installers/install-test.sh)). The machine starts the image's own kernel and graphical installer with a few files added for the test alone: answers to what the installer still asks (English in Portugal, a user `tare` with that password, the whole disk), the installer's log on the machine's serial port, and each step of `debian-hooks.sh` named there as it starts and ends. The test follows that log in place of waiting on the clock: it says each stage as it starts, ends when the installer restarts the machine, and stops early, with a picture of the screen, when a step fails or when the log and the screen have had nothing new for five minutes, which is an installer that asks what the answers do not have. It then starts the new system from the disk and asks it through QEMU's guest agent, which the installer puts in a system installed in QEMU, whether it came up to its login screen, with the test's user and no unit that failed. The machine has no network card, as the image needs none (`LINUX_TOOLBOX_TEST_NIC=1` gives it one), and its disk is written without waiting for it to reach the real one. Its files go to `dist/install-test`: the disk, the installer's log, the toolbox's own log from the new system and the pictures. It needs what `make boot-test` does, with xorriso, cpio and jq; with `/dev/kvm` it takes some five minutes, of which the packages are two and the toolbox's own part one and a half. Four variables say what it tries:

- `FIRMWARE=uefi` installs with UEFI. Unasked, it is a BIOS.
- `FILES=tree` puts this tree's `debian-preseed.cfg`, `debian-hooks.sh`, `debian-late.sh` and `install.sh` (from `bash bundle`) in the installer in place of the image's, so a change to any of them is tried without building the image again; `make iso` is then only for a change to what is on the image itself, such as its packages.
- `SAVE=late` stops the install just before that step of `debian-hooks.sh` (`connect`, `network`, `packages` or `late`), saves the machine as it is then, and ends. `FROM=late` starts from the saved machine, in seconds, and goes on to the end: with `FILES=tree` it takes the tree's scripts as they are now, so a change to `debian-late.sh` or `install.sh` is tried without the minutes of installing packages before it. The answers stay the ones the machine was saved with, since the installer has read them by then. Both need `qemu-img` (the `qemu-utils` package, which `make setup` installs).

The scripts share one file, `lib.sh`: the colours, the status lines (`ok`, `info`, `notice`, `fail`, `unsupported`), the yes/no question (`confirm`) and the checks (`require_user`, `require_root`, `require_commands`, `require_arch`, `require_distro`), plus the download helper (`fetch_url`), the copy kept of a file that a step replaces (`backup_file`) and a few lookups that more than one script needs (`pkg_installed`, `proxy_env`, `bundled_claude`). The installer reads it once and puts it in front of every script it runs. A script that you run on its own, such as `./desktop/install-desktop.sh --status`, reads the `lib.sh` in its own folder or else the checkout's `common/lib.sh`, so a downloaded script needs `lib.sh` beside it.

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

Run `make check` for syntax and style checks, and `make test` for the isolated installer behavior tests. They are in two groups, the toolbox's (`tests/toolbox.sh`) and the installer image's (`tests/iso.sh`), which `test` reads and runs: `make test-toolbox` and `make test-iso` run one, and `bash test test_menu` runs the tests named. Each test runs on its own, so one that fails says its line and the others still run. After exporting Dhruva's settings over `desktop/dhruva_config.json`, run `make dhruva` to write them into the desktop script, which carries its own copy. `make dhruva-fixes` checks the fixes to Dhruva that the desktop script carries against Dhruva's release on extensions.gnome.org and their pull requests (it needs `gh`): it fails when a fix can come out because the release has it, no longer fits the release, or differs from its pull request. A release's pull request runs it too, so a release waits until the fixes are in order. Pull requests run both targets, and a release is published only when the PR's Check workflow passed. Merging a release PR then creates the tag and publishes the bundled `install.sh` as the release's one file.

## Security and privacy

No credentials, API keys, access tokens, private keys, or personal configuration are intentionally stored in this repository. Tracked content consists only of public project files.

Authentication is handled interactively by the installed CLIs. Their credentials remain in the current user's local configuration and are not copied into this repository. Never commit `.env` files, tokens, generated credentials, or machine-specific configuration.

## License

Licensed under the [MIT License](LICENSE). Adwaita Sans, the font of the installer image ([`installers/AdwaitaSans-Regular.ttf`](installers/AdwaitaSans-Regular.ttf)), is GNOME's, under the SIL Open Font License 1.1 ([`installers/AdwaitaSans-LICENSE`](installers/AdwaitaSans-LICENSE)).
