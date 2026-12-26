#!/usr/bin/env bash
# Desktop setup for GNOME on apt systems (made on Ubuntu 26.10): apps from their makers' signed apt repositories,
# the upstream GNOME Shell session and extensions, the Adwaita look, and a cleanup of what a desktop does not use.
# Usage: install-desktop.sh [--status | --sources] [STEP...]   (no step means all, in this order)
#        install-desktop.sh --snap-profile
#   upgrade         apt upgrade, then autoremove and autoclean
#   firefox         Firefox .deb from Mozilla's apt repository with the language pack for your locale; copies
#                   the Snap profile and removes Debian's Firefox ESR
#   vscode          VS Code .deb from Microsoft's apt repository, with the Claude Code extension
#   claude-desktop  Claude Desktop from Anthropic's apt repository
#   chatgpt         OpenAI's apt repository for ChatGPT, and its key; installs nothing
#   libreoffice     LibreOffice Writer, Calc and Impress .debs from the distribution, with the language pack for
#                   your locale and, on GNOME, its GNOME integration and GNOME's Document Scanner; the dock gets
#                   the Start Center with the toolbox's icon in place of Writer
#   software-next   Software Next, GNOME Software built as a Flatpak, from FlatPark for every user, in place of
#                   the GNOME Software .debs, which it removes and pins out; keeps PackageKit, fwupd, Flatpak
#                   and what Debian's gnome-core installed
#   software        GNOME Software, the app store, with its plugins for apt packages and Flatpak, and the
#                   Flathub and FlatPark remotes for every user, and Flathub for your own account too;
#                   it is the updater, as on Fedora, and unattended-upgrades keeps the distribution's settings;
#                   an apt hook converts the app catalogue's JPEG XL icons to PNG, which GTK can draw
#   budslink        BudsLink, a Flatpak from Flathub for every user: battery levels and noise control for
#                   Bluetooth earbuds; adds Flatpak, Flathub and FlatPark where they are missing
#   gnome           Dhruva (the dock, with the fixes that wait in its pull requests) and AppIndicator from
#                   extensions.gnome.org, Extension Manager, and the GNOME session in place of the Ubuntu
#                   session and Ubuntu's extensions; then it switches back on what those left off
#                   (Super+Up/Down, Super+Left/Right, dragging a window to a screen edge) and forgets
#                   extensions that are no longer installed, with their settings
#   extensions      Bluetooth Battery Meter, Hide Top Bar, No overview at start-up and Vitals (left off) from
#                   extensions.gnome.org, with the settings of every extension the toolbox installs and, on
#                   Ubuntu, the Ubuntu logo on the dock's Show Apps button
#   look           Adwaita in every app (following light/dark and the accent colour), minimize/maximize buttons,
#                   Super+D to show the desktop, and Firefox, Claude and VS Code pinned to the dock; on Ubuntu
#                   also Yaru icons, the orange accent and Ubuntu's wallpaper
#   yaru            Not on Ubuntu, where the look step does it. Ubuntu's look on Debian and Fedora: Yaru from the
#                   distribution's own packages, with its icons and the orange accent set; its GTK theme, Shell
#                   theme and sounds are installed for you to choose. The one step that runs with dnf, and
#                   the one that no install takes by itself: it runs when you ask for it
#   boot            Debian only. The maker's logo from the firmware while the system starts (Plymouth's bgrt
#                   theme, as on Ubuntu and Fedora) in place of the kernel's messages, and the GRUB menu hidden
#                   (Esc during its one second brings it up). A theme of your own that is set stays
#   updaters        Ubuntu only. Remove Ubuntu's Software Updater, its notices and its release-upgrade
#                   window, where GNOME Software shows the updates
#   debloat         Ubuntu only. Remove telemetry, crash reporters, server and VM packages, the Help app,
#                   Ubuntu's driver tool where it has no driver for this hardware, and Chinese input methods
#                   where they are not in use
#   --status        print one "step<TAB>state" line per step; changes nothing
#   --sources       only add the keys, apt repositories and apt settings of the given steps, without updating
#                   apt's lists or installing anything: install.sh adds every repository first, then updates once
#   --snap-profile  only copy Firefox's Snap profile to ~/.mozilla/firefox, before the Ubuntu cleanup deletes it
# Runs as your regular user, since GNOME settings belong to the user; it uses sudo for system changes. In an
# image's part (LINUX_TOOLBOX_PART=image) it runs as root, and what a step would set up for you, it sets up as
# the defaults of every user: extensions, launchers and icons in /usr/local/share, settings in a dconf database
# of the system (/etc/dconf/db/linux_toolbox.d), the theme service for every user, gtk.css in /etc/skel and in
# the home of each account that has none. What belongs to one account alone is left out there: a Firefox
# profile, VS Code's extension.
set -euo pipefail

# install.sh puts lib.sh in front of this script. On its own, the script reads the copy beside it (the two
# downloaded together) or else the checkout's common/lib.sh.
# shellcheck source=common/lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	. "$(dirname -- "${BASH_SOURCE[0]:-/}")/../common/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }
require_user

all_steps=(upgrade firefox vscode claude-desktop chatgpt libreoffice software-next software budslink gnome extensions look yaru
	boot updaters debloat)
status=0
mode=steps
case ${1:-} in
--status)
	status=1
	shift
	;;
--sources | --snap-profile)
	mode=${1#--}
	shift
	;;
esac
(($#)) || set -- "${all_steps[@]}"
for step; do
	[[ " ${all_steps[*]} " == *" $step "* ]] || {
		echo "Unknown step: $step (steps: ${all_steps[*]})" >&2
		exit 2
	}
done
detect_distro
# Every step but yaru needs apt. With dnf, the states of the others read "needs apt", and a run of one stops here.
if [[ $pkg_manager != apt ]] && ((! status)); then
	for step; do
		[[ $step == yaru ]] ||
			fail "The desktop setup needs apt (Debian, Ubuntu and their derivatives); with dnf, only its yaru step runs."
	done
fi

# The updaters and debloat steps remove what Ubuntu itself adds to a desktop, so they run on Ubuntu alone (the
# ID in /etc/os-release, as for the Ubuntu cleanup). Elsewhere their state reads "Ubuntu only" and they change
# nothing: Debian installs little of it, and what it shares by name (the Help app) is its own choice to keep.
on_ubuntu() { [[ $distro == ubuntu ]]; }
# The boot step sets up on Debian what Ubuntu and Fedora already have (ID=debian alone: a derivative such as
# Ubuntu or Mint has its own boot screen).
on_debian() { [[ $distro == debian ]]; }

# What the steps remove. The status reads these lists too, so they come before any step.
telemetry_packages=(
	whoopsie ubuntu-insights                   # Ubuntu's telemetry
	apport apport-gtk apport-core-dump-handler # crash reports
	kdump-tools kexec-tools makedumpfile crash # kernel crash dumps, for servers
)
# whoopsie-preferences and libinsights1 stay: GNOME Settings depends on them, and they send nothing on their own.
unused_apps=(yelp gnome-user-docs ubuntu-docs) # the Help app and the manuals it opens
# Chinese input methods an Ubuntu install comes with, whatever its language: the table engine with its Cangjie,
# Quick and Wubi tables, Pinyin, Chewing, and the libraries those leave behind. IBus itself stays: GNOME types
# through it. They stay too where chinese_input_used.
chinese_input=(
	ibus-table ibus-table-cangjie ibus-table-cangjie-big ibus-table-cangjie3 ibus-table-cangjie5
	ibus-table-quick-classic ibus-table-wubi
	ibus-libpinyin ibus-libpinyin-common libpinyin15 libpinyin-data
	ibus-chewing libchewing3 libchewing3-data
)
# Ubuntu's Software Updater, its notices and its release-upgrade window: GNOME Software shows the updates instead.
# The command-line do-release-upgrade stays, in ubuntu-release-upgrader-core.
ubuntu_updaters=(update-manager update-notifier ubuntu-release-upgrader-gtk)
# The boot step's GRUB settings, in a file of their own that grub-mkconfig reads after /etc/default/grub.
# LINUX_TOOLBOX_DEFAULT_DIR stands in for /etc/default, for the tests.
default_dir=${LINUX_TOOLBOX_DEFAULT_DIR:-/etc/default}
grub_boot_file=$default_dir/grub.d/linux-toolbox-boot.cfg
# grub-mkconfig sources it with /bin/sh. One second of a hidden menu, not none: GRUB looks for Esc only while it
# waits. splash starts Plymouth's logo, and loglevel=3 keeps the firmware's ACPI complaints off the screen, should
# the logo fail; each is added once to the options already there. An empty GRUB_BACKGROUND is Debian's way to say
# no picture: without it Debian's blue wallpaper fills the screen for the moment between the hidden menu and the
# logo. A picture you chose yourself stays.
grub_boot_settings=$(
	cat <<'EOF'
# Written by linux-toolbox (install-desktop.sh): the maker's logo while the system starts, and no GRUB menu.
# Press Esc while the system starts to see the menu. To undo it, delete this file and run sudo update-grub.
GRUB_TIMEOUT=1
GRUB_TIMEOUT_STYLE=hidden
for linux_toolbox_option in quiet splash loglevel=3; do
	case " $GRUB_CMDLINE_LINUX_DEFAULT " in
	*" $linux_toolbox_option "*) ;;
	*) GRUB_CMDLINE_LINUX_DEFAULT="${GRUB_CMDLINE_LINUX_DEFAULT:+$GRUB_CMDLINE_LINUX_DEFAULT }$linux_toolbox_option" ;;
	esac
done
[ -n "${GRUB_BACKGROUND+x}" ] || GRUB_BACKGROUND=
unset linux_toolbox_option
EOF
)
gnome_extensions=(dhruva@narkagni appindicatorsupport@rgcjonas.gmail.com)
# Where extensions installed for every user are, the distribution's and then an image part's; your own are under
# your home (extension_dir).
system_extensions=/usr/share/gnome-shell/extensions
local_extensions=/usr/local/share/gnome-shell/extensions
# The Ubuntu installer's own setting, which the installed system keeps: it clears Super+Up and Super+Down
# (maximize and restore), so that the installer's window stays as it is. No package owns the file.
installer_override=/usr/share/glib-2.0/schemas/20_ubuntu-desktop-installer-wm.gschema.override
# The extensions step's own.
# No overview at start-up lands a login on the desktop instead of the overview, as Ubuntu Dock does on Ubuntu.
more_extensions=(Bluetooth-Battery-Meter@maniacx.github.com hidetopbar@mathieu.bidon.ca no-overview@fthx
	Vitals@CoreCoding.com)
# Installed but not turned on: switch it on in Extension Manager when you want it.
off_extensions=(Vitals@CoreCoding.com)
# The settings of the extensions from both steps, as dconf dump /org/gnome/shell/extensions/ prints them; other
# settings keep their defaults. Dhruva's are those of desktop/dhruva_config.json, the file its Export button
# writes, put here by make dhruva. Left out: what belongs to one machine (Bluetooth Battery Meter's paired devices, the path of Dhruva's
# Show Apps icon, which the extensions step sets) and what is a record rather than a choice (the version and
# the defaults that Dhruva last saw).
extension_settings=$(
	cat <<'EOF'
[dhruva]
active-preset='macos'
blur-brightness=0.26000000000000001
blur-enabled=true
blur-highlight-angle=310.0
blur-intensity=9.0
blur-tint-opacity=0.20000000000000001
blur-vibrancy=1.6000000000000001
border-radius=33
click-effect='bounce'
clock-font-size=14
dock-margin=6
dock-theme='ash'
dynamic-panel=true
grid-button-position='END'
hide-mode='intelligent'
hover-zoom=true
hover-zoom-factor=1.3999999999999999
icon-size=46
indicator-glow=true
minimize-effect='magic-lamp'
scroll-action-app=true
scroll-action-dock=true
show-app-separator=true
show-apps-preview=true
show-mounts=true
show-music-pill=true
show-notification-badges=true
show-on-all-monitors=true
show-trash=true
use-24h-clock=true

[appindicator]
compact-mode-enabled=true
icon-brightness=0.0
icon-contrast=0.0
icon-opacity=240
icon-saturation=0.0
icon-size=0

[Bluetooth-Battery-Meter]
circle-widget-color=0
circle-widget-custom-colors=['#ff7800', '#ff7800', '#15c931', '#15c931', '#15c931', '#15c931', '#15c931', '#15c931', '#15c931', '#15c931']
disable-level-in-icon=false
enable-battery-indicator-text=false
enable-battery-level-text=true
enable-companion=true
enable-multi-indicator-mode=true
hide-bluetooth-indicator=2
indicator-type=1
level-bar-position=1
level-indicator-color=1
level-indicator-custom-colors=['#ff7800', '#ff7800', '#15c931', '#15c931', '#15c931', '#15c931', '#15c931', '#15c931', '#15c931', '#15c931']
level-indicator-type=0
popup-in-quick-settings=false
swap-icon-text=true

[hidetopbar]
enable-active-window=false
enable-intellihide=false
hot-corner=true
keep-round-corners=true
mouse-sensitive=true
mouse-triggers-overview=false
show-in-overview=true

[vitals]
battery-colors=@as []
fan-colors=@as []
gpu-colors=@as []
hide-icons=false
icon-style=0
include-static-gpu-info=true
include-static-info=false
memory-colors=@as []
processor-colors=@as []
show-battery=true
show-gpu=true
temperature-colors=@as []
use-processor-cpufreq=true
EOF
)
snap_profile=$HOME/snap/firefox/common/.mozilla/firefox
claude_extension=anthropic.claude-code
libreoffice_apps=(writer calc impress)
budslink=io.github.maniacx.BudsLink
# Software Next has the app ID of the GNOME Software .debs it replaces. The pin that keeps them out says it has.
software_next=org.gnome.Software
software_next_pin=/etc/apt/preferences.d/linux-toolbox-no-gnome-software.pref
gnome_software_debs=(gnome-software gnome-software-common gnome-software-plugin-deb gnome-software-plugin-flatpak
	gnome-software-plugin-fwupd gnome-software-plugin-snap)
# Where your own data files go, and in an image's part every user's: GNOME looks in /usr/local/share before
# /usr/share for extensions, launchers and icons.
! image_part || export XDG_DATA_HOME=$image_root/usr/local/share
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
# The service that has GTK 3 apps follow the light/dark style and the accent colour, and its program as the
# service names it.
theme_service=$HOME/.config/systemd/user/gtk3-theme-auto.service
# The same service for every user, as an image's part writes it.
system_theme_service=$image_root/etc/systemd/user/gtk3-theme-auto.service
theme_program=$HOME/.local/bin/gtk3-theme-auto
theme_exec=%h/.local/bin/gtk3-theme-auto
theme_condition=
if image_part; then
	theme_service=$system_theme_service
	theme_exec=/usr/local/libexec/linux-toolbox/gtk3-theme-auto
	theme_program=$image_root$theme_exec
	# Not for the login screen, which is a desktop session of a system account.
	theme_condition=$'\nConditionUser=!@system'
fi
# GTK 3's Adwaita has its blue written out in each rule, so GTK 3 apps do not follow GNOME's accent colour by
# themselves. The look step writes those rules again here, light and dark, with a colour's name where the blue
# was (gtk3_accent_rules), and the theme service gives that name the accent's colour. GTK 3's library, under
# system_usr, holds the theme's style sheets.
system_usr=/usr
accent_rules=$data_home/linux-toolbox
# An image's part collects the settings its steps write in a dconf database of its own, and publishes them as a
# database of the system, which gives every user's settings their defaults.
defaults_dir=$image_root/var/lib/linux-toolbox/defaults
dconf_dir=$image_root/etc/dconf
defaults_ready=0
user_icons=$data_home/icons/hicolor
# On Ubuntu, Dhruva's Show Apps button gets the Ubuntu logo in orange with no tile behind it: Yaru's one-colour logo,
# recoloured and cropped to its edges. Dhruva takes the icon as a file's path, which is under your home, so
# the extensions step sets it apart from extension_settings. The icon is desktop/ubuntu-logo-orange.svg, kept
# here too since this script also runs with no file beside it.
dhruva_logo=$user_icons/scalable/places/ubuntu-logo-orange.svg
dhruva_logo_key=/org/gnome/shell/extensions/dhruva/custom-grid-icon
dhruva_logo_svg=$(
	cat <<'EOF'
<svg version="1.1" viewBox="1.77 2.23 12 12" xmlns="http://www.w3.org/2000/svg">
 <g fill="#E95420">
  <path d="m10.176 10.551a1.675 1.675 0 0 1 1.6738 1.6738 1.675 1.675 0 0 1-1.6738 1.6758 1.675 1.675 0 0 1-1.6758-1.6758 1.675 1.675 0 0 1 1.6758-1.6738z"/>
  <path d="m4.5898 10.086a4.04 4.04 0 0 0 2.7754 2.125 1.445 1.445 0 0 0 0.41016 0.06445 2.355 2.355 0 0 0 0.5 1.4004 5.5 5.5 0 0 1-1.1855-0.125 5.435 5.435 0 0 1-3.9258-3.291 2.415 2.415 0 0 0 1.4258-0.17383z"/>
  <path d="m3.5898 6.2344a1.675 1.675 0 0 1 1.6758 1.6758 1.675 1.675 0 0 1-1.6758 1.6758 1.675 1.675 0 0 1-1.6758-1.6758 1.675 1.675 0 0 1 1.6758-1.6758z"/>
  <path d="m12.775 5.1992a5.5 5.5 0 0 1-0.27539 6.416 2.29 2.29 0 0 0-0.80078-1.2402 4.04 4.04 0 0 0 0.52539-1.3008 4.11 4.11 0 0 0-0.38867-2.7734 2.425 2.425 0 0 0 0.93945-1.1016z"/>
  <path d="m8.1191 2.7402a5.5 5.5 0 0 1 0.51562 0.015625 2.315 2.315 0 0 0-0.45898 0.97461 3.21 3.21 0 0 0-0.050781 0.375 4.06 4.06 0 0 0-3.2891 1.7598 2.42 2.42 0 0 0-0.76172-0.31445 2.325 2.325 0 0 0-0.5-0.050781h-0.125a5.5 5.5 0 0 1 4.6699-2.7598z"/>
  <path d="m10.551 2.5645a1.675 1.675 0 0 1 1.6738 1.6758 1.675 1.675 0 0 1-1.6738 1.6738 1.675 1.675 0 0 1-1.6758-1.6738 1.675 1.675 0 0 1 1.6758-1.6758z"/>
 </g>
</svg>
EOF
)
# The dock gets one launcher for the whole suite, the Start Center, in place of the Writer that Ubuntu pins. Yaru
# draws its own icon under the launcher's icon name and a theme's icon wins over your hicolor folder, so the
# toolbox's icon goes there under a name of its own, with a copy of the launcher in your applications folder
# that asks for it. The icon is desktop/libreoffice-startcenter-custom.svg, kept here too since this script
# also runs with no file beside it.
system_apps=/usr/share/applications
user_apps=$data_home/applications
startcenter=libreoffice-startcenter
startcenter_icon=$(
	cat <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <defs>
    <linearGradient id="paper" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#ffffff"/>
      <stop offset="1" stop-color="#e9edf2"/>
    </linearGradient>
    <linearGradient id="fold" x1="0" y1="1" x2="1" y2="0">
      <stop offset="0" stop-color="#c9d1dc"/>
      <stop offset="1" stop-color="#f4f6f9"/>
    </linearGradient>
    <filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">
      <feDropShadow dx="0" dy="4" stdDeviation="5" flood-color="#000" flood-opacity="0.35"/>
    </filter>
  </defs>

  <!-- no background tile: the document alone, enlarged to fill the icon -->
  <g transform="translate(128 128) scale(1.2) translate(-126 -129)">
    <!-- document with folded corner -->
    <g filter="url(#shadow)">
      <path d="M70 44 H158 L196 82 V200 a14 14 0 0 1 -14 14 H70 a14 14 0 0 1 -14 -14 V58 a14 14 0 0 1 14 -14 Z" fill="url(#paper)"/>
      <path d="M158 44 L196 82 H170 a12 12 0 0 1 -12 -12 Z" fill="url(#fold)"/>
    </g>

    <!-- suite bars: Writer, Calc, Impress, Draw -->
    <rect x="78" y="100" width="98" height="16" rx="8" fill="#2a8ef0"/>
    <rect x="78" y="126" width="78" height="16" rx="8" fill="#22b35e"/>
    <rect x="78" y="152" width="98" height="16" rx="8" fill="#f2711c"/>
    <rect x="78" y="178" width="58" height="16" rx="8" fill="#f5c211"/>
  </g>
</svg>
EOF
)
# GNOME Software is the updater, as on Fedora: it downloads apt updates and installs them at a restart.
# unattended-upgrades keeps the distribution's settings, which install its security fixes in the background.
# These are the files this script wrote before to change them: one more origin to install from each, and the
# one that switched it off.
apt_conf=/etc/apt/apt.conf.d

# Debian's app catalogue ships its icons in JPEG XL, and GTK 4.24 draws nothing for a JPEG XL file given as an app
# icon: GNOME Software shows most apps without one. After each apt update, this converts them to PNG under the
# same names, which GTK draws by their content. The step first checks that GTK still draws nothing for one, and
# removes both files once it draws it (Debian bug report sent on 2026-12-20).
png_icons_script=/usr/local/libexec/linux-toolbox/png-catalog-icons
png_icons_hook=$apt_conf/60linux-toolbox-png-catalog-icons
png_icons_content=$(
	cat <<'EOF'
#!/bin/sh
# Written by linux-toolbox (install-desktop.sh). apt runs it after each update, through
# /etc/apt/apt.conf.d/60linux-toolbox-png-catalog-icons: it converts the app catalogue's JPEG XL icons to PNG,
# under the same names, because GTK draws nothing for a JPEG XL app icon.
command -v djxl >/dev/null || exit 0
is_jxl() {
	case $(head -c 2 "$1" | od -An -tx1 | tr -d ' \n') in
	ff0a | 0000) return 0 ;;
	esac
	return 1
}
# An update replaces a whole folder, so its first icon tells whether the folder is converted.
for dir in /var/lib/swcatalog/icons/*/*/; do
	set -- "$dir"*.jxl
	if [ ! -f "$1" ] || ! is_jxl "$1"; then
		continue
	fi
	find "$dir" -maxdepth 1 -name '*.jxl' -type f -print0 |
		xargs -0 -r -n 16 -P "$(nproc)" sh -c '
			for file; do
				if djxl --quiet "$file" "$file.png" >/dev/null 2>&1; then
					mv -f "$file.png" "$file"
				else
					rm -f "$file.png"
				fi
			done' sh
done
EOF
)
png_icons_hook_content="// Written by linux-toolbox (install-desktop.sh): convert the app catalogue's JPEG XL icons to PNG.
// It runs after 50appstream's refresh, which unpacks the icons.
APT::Update::Post-Invoke-Success {
	\"if [ -x $png_icons_script ]; then $png_icons_script || true; fi\";
};"
# The check: a JPEG XL icon of 16 by 16 pixels, drawn as GNOME Software draws an app icon from a file. Python
# prints draws or fails; it prints nothing when it cannot tell (no display, or no GTK 4 for Python).
png_icons_sample=/wpDwEoIABAAeABLGIsVANSIMSfGiXkAZ3C4A8BCSz2MOq9deqFb+AM=
png_icons_check=$(
	cat <<'EOF'
import sys
try:
    import gi
    gi.require_version("Gtk", "4.0")
    from gi.repository import Gio, Gtk
except (ImportError, ValueError):
    sys.exit()
if not Gtk.init_check():
    sys.exit()
icon = Gtk.IconPaintable.new_for_file(Gio.File.new_for_path(sys.argv[1]), 16, 1)
snapshot = Gtk.Snapshot()
icon.snapshot(snapshot, 16, 16)
print("draws" if snapshot.to_node() else "fails")
EOF
)
old_unattended_files=(51unattended-upgrades-mozilla 51unattended-upgrades-vscode 51unattended-upgrades-claude-desktop
	51unattended-upgrades-ubuntu-updates 99linux-toolbox-no-unattended-upgrades)

# ---------- Package helpers ----------
# Print the version apt would install, "(none)" when it has none, or nothing for a package it does not know.
# LC_ALL=C: apt translates "Candidate:".
pkg_candidate() {
	LC_ALL=C apt-cache policy -- "$1" 2>/dev/null | awk '$1 == "Candidate:" {print $2}'
}

# A package apt could install: Ubuntu's own packages are missing on Debian.
pkg_available() {
	local candidate
	candidate=$(pkg_candidate "$1")
	[[ -n $candidate && $candidate != '(none)' ]]
}

# Keep each package's own conffile choices: an upgrade never stops to ask about a changed /etc file.
apt_get() {
	sudo env DEBIAN_FRONTEND=noninteractive apt-get -q -o DPkg::Lock::Timeout=300 \
		-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
}

apt_install() {
	local missing=() package
	for package; do
		pkg_installed "$package" || missing+=("$package")
	done
	((${#missing[@]})) || return 0
	info "Installing ${missing[*]}..."
	apt_get install -y "${missing[@]}"
	ok "${missing[*]} installed"
}

# Purging a package that a desktop metapackage depends on (Ubuntu's, or Debian's gnome-core) removes the
# metapackage too, and a later apt autoremove would then remove the whole desktop. Mark what it installed as
# installed by hand first.
keep_desktop_packages() {
	local meta deps
	for meta in ubuntu-desktop ubuntu-desktop-minimal gnome-core gnome task-gnome-desktop; do
		pkg_installed "$meta" || continue
		mapfile -t deps < <(apt-cache depends --installed "$meta" |
			awk '/^ *(PreDepends|Depends|Recommends):/ && $2 !~ /^</ {print $2}' |
			grep -vxE 'gnome-shell-ubuntu-extensions|ubuntu-session' | sort -u)
		((${#deps[@]} == 0)) || sudo apt-mark manual "${deps[@]}" >/dev/null
	done
}

# Purge the given packages that are installed, and pin all of them below zero so that no Recommends brings
# them back. The pin goes in /etc/apt/preferences.d/<name>.
purge_and_block() {
	local pin=$1 present=() package changed=0
	shift
	for package; do
		! pkg_installed "$package" || present+=("$package")
	done
	if ((${#present[@]})); then
		keep_desktop_packages
		info "Removing ${present[*]}..."
		apt_get purge -y "${present[@]}"
		ok "${present[*]} removed"
	fi
	write_root_file "/etc/apt/preferences.d/$pin" "# Written by linux-toolbox (install-desktop.sh). Delete this file to allow these packages again.
Package: $*
Pin: release *
Pin-Priority: -10"
}

# Take away a pin that purge_and_block wrote before 3.2.0, and that no step writes any more: the block on
# Ubuntu's session where there is no Ubuntu session, and the one on Yaru, which is a theme and nothing else.
unblock() {
	local pin=/etc/apt/preferences.d/$1
	[[ -e $pin ]] || return 0
	sudo rm -f -- "$pin"
	ok "$1 removed: apt may install those packages again"
}

# Write a system file when its content differs, and set the caller's changed=1 when it did.
write_root_file() {
	local file=$1 content=$2
	if [[ -f $file && $(<"$file") == "$content" ]]; then
		return 0
	fi
	sudo install -d -m 755 "$(dirname -- "$file")"
	printf '%s\n' "$content" | sudo tee "$file" >/dev/null
	changed=1
}

# Succeeds, and says so, when an apt source file other than $1 already holds the repository $3, whose URL the
# extended regex $2 matches. Mozilla's own instructions write mozilla.list, and older VS Code packages vscode.list.
# The same repository in a second file makes apt warn at every update, and with another Signed-By it refuses
# to read its sources at all. Only a source that apt reads counts: not a line that is a comment, nor an entry of
# the current format (a .sources file, its entries parted by empty lines) that "Enabled: no" switches off.
kept_source() {
	local file found=''
	for file in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
		[[ -f $file && ${file##*/} != "$1" ]] || continue
		if [[ $file == *.sources ]]; then
			# The URL comes by the environment: awk would read the backslashes of -v as its own.
			url=$2 awk 'BEGIN { RS = ""; FS = "\n" }
				{
					on = 1
					named = 0
					for (i = 1; i <= NF; i++) {
						if ($i ~ /^#/) continue
						if (tolower($i) ~ /^enabled:[ \t]*(no|false|off|disable|without|0)[ \t]*$/) on = 0
						if ($i ~ ENVIRON["url"]) named = 1
					}
					if (on && named) kept = 1
				}
				END { exit !kept }' "$file" || continue
		else
			grep -qsE "^[^#]*$2" "$file" || continue
		fi
		found=1
		break
	done
	[[ -n $found ]] || return 1
	notice "Kept the $3 repository that is already configured"
}

# Install an apt signing key when it is missing, checked against its fingerprint when one is given. Sets the
# caller's changed=1 when it installed one.
install_key() {
	local url=$1 key=$2 fingerprint=${3:-} file=$tmp_dir/key host
	[[ ! -s $key ]] || return 0
	command -v gpg >/dev/null || apt_install gnupg
	host=${url#https://}
	info "Downloading the signing key from ${host%%/*}..."
	fetch_url "$url" -o "$file"
	if [[ -n $fingerprint ]] && ! gpg --with-colons --show-keys "$file" 2>/dev/null |
		awk -F: -v want="$fingerprint" '$1 == "fpr" && $10 == want {found = 1} END {exit !found}'; then
		fail "The key from $url does not have the expected fingerprint $fingerprint."
	fi
	sudo install -D -m 644 "$file" "$key"
	ok "Signing key installed${fingerprint:+, fingerprint $fingerprint}"
	changed=1
}

# Update apt's lists for a step that installs from a repository. Every repository is added before the first
# update, by install.sh (which then sets LINUX_TOOLBOX_APT_FRESH=1) and by this script for its own steps, so one
# update serves them all: a step updates again only when it wrote a source itself (the caller's changed=1).
refresh_lists() {
	if ((changed)) || [[ ${LINUX_TOOLBOX_APT_FRESH:-0} != 1 ]]; then
		apt_update sudo env LC_ALL=C
		LINUX_TOOLBOX_APT_FRESH=1
	fi
}

# Print the language pack named $1-<language> for the system's language, when it is not US English and there is
# one: the pack for the region ($1-pt-br) where there is one, else the one for the language ($1-fr). Firefox's
# and LibreOffice's packs are both named this way.
language_pack() {
	local prefix=$1 locale=${LC_ALL:-${LC_MESSAGES:-${LANG:-}}} package
	# pt_BR.UTF-8 and pt_BR@euro read pt-br.
	locale=${locale%%[.@]*}
	locale=${locale,,}
	locale=${locale//_/-}
	case $locale in '' | c | posix | en-us) return 0 ;; esac
	for package in "$prefix-$locale" "$prefix-${locale%%-*}"; do
		if pkg_available "$package"; then
			echo "$package"
			return 0
		fi
	done
}

# ---------- Firefox helpers ----------
# Print the process ids of the Snap's Firefox. Found by the program each process runs, not by its command line:
# install.sh runs this script with bash -c, so the script's own text, which names the Snap's folder, is on a
# command line too, and pgrep -f would always find it.
snap_firefox_pids() {
	local exe
	for exe in /proc/[0-9]*/exe; do
		[[ $(readlink "$exe" 2>/dev/null) == /snap/firefox/* ]] || continue
		exe=${exe%/exe}
		echo "${exe##*/}"
	done
}

# Bookmarks, passwords and add-ons come along from the Snap, which the Ubuntu cleanup deletes. Firefox must be
# closed for the copy to be whole: it is asked to quit, after a yes.
copy_snap_profile() {
	local pids tries=0
	[[ -d $snap_profile && ! -d $HOME/.mozilla/firefox ]] || return 0
	mapfile -t pids < <(snap_firefox_pids)
	if ((${#pids[@]})); then
		confirm "Firefox is open. Close it now, so that its Snap profile can be copied whole?" ||
			fail "Close Firefox first, so that its Snap profile can be copied whole."
		info "Closing Firefox..."
		kill "${pids[@]}" 2>/dev/null || true
		while mapfile -t pids < <(snap_firefox_pids) && ((${#pids[@]})); do
			((++tries < 40)) || fail "Firefox is still running. Close it, then run this again."
			sleep 0.5
		done
	fi
	mkdir -p "$HOME/.mozilla"
	cp -a "$snap_profile" "$HOME/.mozilla/firefox"
	ok "Firefox's Snap profile copied to ~/.mozilla/firefox"
}

# Succeeds when the given firefox version is one that apt's package lists have from Mozilla's repository.
from_mozilla() {
	apt-cache madison firefox 2>/dev/null |
		awk -F ' *[|] *' -v version="$1" '$2 == version && $3 ~ /packages\.mozilla\.org/ {found = 1} END {exit !found}'
}

# ---------- GNOME helpers ----------
have_gnome() {
	command -v gnome-shell >/dev/null && command -v gsettings >/dev/null
}

# Set a GNOME setting when this GNOME has it (accent-color, for one, is GNOME 47 and newer).
gnome_set() {
	if gsettings writable "$1" "$2" >/dev/null 2>&1; then
		gsettings set "$@"
	else
		notice "This GNOME has no $1 $2 setting; left as it is"
	fi
}

# From one of Adwaita's GTK 3 style sheets, read as input: every rule that carries the theme's blue, with only
# the declarations that have it, and @linux_toolbox_accent where the blue was. A darker or lighter blue becomes
# that colour mixed with black or white, as much as gives the theme's own shade when the colour is its blue.
# The colour names the theme gives an app's own style sheet (theme_selected_bg_color) follow. Fails when the
# sheet has no such rule. awk reads the fractions as the C locale does.
gtk3_accent_rules() {
	# shellcheck disable=SC2016 # awk's own $0
	LC_ALL=C awk '
		function hexval(text, i, value) {
			value = 0
			text = tolower(text)
			for (i = 1; i <= length(text); i++) value = value * 16 + index("0123456789abcdef", substr(text, i, 1)) - 1
			return value
		}
		# Whether a colour is one of the blues of the theme: its hue, and enough of it to tell from a grey.
		function is_accent(r, g, b, max, min, hue) {
			max = r > g ? r : g
			if (b > max) max = b
			min = r < g ? r : g
			if (b < min) min = b
			if (max == 0 || (max - min) / max < 0.35 || max != b) return 0
			hue = 4 + (r - g) / (max - min)
			return hue >= 3.3 && hue <= 4.02
		}
		function distance(r, g, b, r2, g2, b2, d, e) {
			d = r > r2 ? r - r2 : r2 - r
			e = g > g2 ? g - g2 : g2 - g
			if (e > d) d = e
			e = b > b2 ? b - b2 : b2 - b
			return e > d ? e : d
		}
		# The name that stands for a blue: the accent itself, or the accent mixed with as much black or white as
		# brings the blue of the theme closest to this one.
		function name_of(r, g, b, key, p, d, best, found) {
			key = r "," g "," b
			if (key in names) return names[key]
			best = distance(r, g, b, base_r, base_g, base_b)
			found = "linux_toolbox_accent"
			for (p = 1; p <= 99; p++) {
				d = distance(r, g, b, base_r * (100 - p) / 100, base_g * (100 - p) / 100, base_b * (100 - p) / 100)
				if (d < best) {
					best = d
					found = sprintf("linux_toolbox_accent_k%02d", p)
				}
				d = distance(r, g, b, base_r + (255 - base_r) * p / 100, base_g + (255 - base_g) * p / 100,
					base_b + (255 - base_b) * p / 100)
				if (d < best) {
					best = d
					found = sprintf("linux_toolbox_accent_w%02d", p)
				}
			}
			if (found != "linux_toolbox_accent" && !(found in defined)) {
				defined[found] = 1
				defines = defines sprintf("@define-color %s mix(@linux_toolbox_accent, %s, 0.%s);\n", found,
					found ~ /_k..$/ ? "black" : "white", substr(found, length(found) - 1))
			}
			return names[key] = found
		}
		# A declaration with the names of the accent where its blues were, or nothing when it has no blue.
		function recoloured(text, out, hit, token, part, n, r, g, b) {
			out = ""
			hit = 0
			while (match(text, /#[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]|rgba?\([^()]*\)/)) {
				token = substr(text, RSTART, RLENGTH)
				out = out substr(text, 1, RSTART - 1)
				text = substr(text, RSTART + RLENGTH)
				if (token ~ /^#/) {
					r = hexval(substr(token, 2, 2))
					g = hexval(substr(token, 4, 2))
					b = hexval(substr(token, 6, 2))
					n = 3
				} else {
					n = split(token, part, /[(), ]+/) - 2
					r = part[2] + 0
					g = part[3] + 0
					b = part[4] + 0
				}
				if ((n != 3 && n != 4) || !is_accent(r, g, b)) {
					out = out token
					continue
				}
				hit = 1
				out = out (n == 4 ? "alpha(@" name_of(r, g, b) ", " part[5] ")" : "@" name_of(r, g, b))
			}
			return hit ? out text : ""
		}
		{ sheet = sheet $0 "\n" }
		END {
			gsub(/\/\*[^*]*\*+([^\/*][^*]*\*+)*\//, "", sheet)
			# The blue of the theme, which every other blue is told from.
			if (!match(sheet, /@define-color theme_selected_bg_color #[0-9a-fA-F]+/)) exit 1
			base = substr(sheet, RSTART + RLENGTH - 6, 6)
			base_r = hexval(substr(base, 1, 2))
			base_g = hexval(substr(base, 3, 2))
			base_b = hexval(substr(base, 5, 2))
			blocks = split(sheet, block, "}")
			for (rule = 1; rule <= blocks; rule++) {
				at = index(block[rule], "{")
				if (!at) {
					# The names the theme gives its colours for the style sheet of an app, the ones that are blue.
					count = split(block[rule], declaration, ";")
					for (i = 1; i <= count; i++)
						if (match(declaration[i], /@define-color [a-z_]+ /)) {
							name = substr(declaration[i], RSTART, RLENGTH)
							text = recoloured(substr(declaration[i], RSTART + RLENGTH))
							if (text != "") named = named name text ";\n"
						}
					continue
				}
				selector = substr(block[rule], 1, at - 1)
				gsub(/[ \t\r\n]+/, " ", selector)
				sub(/^ /, "", selector)
				sub(/ $/, "", selector)
				# Not the steps of an animation, nor what holds them.
				if (selector == "" || selector ~ /^(@|from$|to$|[0-9.]+%$)/) continue
				count = split(substr(block[rule], at + 1), declaration, ";")
				body = ""
				for (i = 1; i <= count; i++) {
					gsub(/^[ \t\r\n]+|[ \t\r\n]+$/, "", declaration[i])
					text = recoloured(declaration[i])
					if (text != "") body = body " " text ";"
				}
				if (body != "") out = out selector " {" body " }\n"
			}
			if (out == "") exit 1
			printf "%s%s%s", defines, out, named
		}'
}

extension_dir() {
	echo "$data_home/gnome-shell/extensions/$1"
}

# Where an extension is installed: your own copy, which GNOME Shell loads first, or else the one for every user,
# as an image's part or a package installs it. Fails when it is in none of them.
installed_extension_dir() {
	local dir
	for dir in "$(extension_dir "$1")" "$local_extensions/$1" "$system_extensions/$1"; do
		[[ ! -d $dir ]] || {
			echo "$dir"
			return 0
		}
	done
	return 1
}

# The half of a step that sets up the desktop: yours, or in an image's part every user's, once the settings
# have somewhere to go (start_defaults).
settings_part() {
	user_part || { image_part && ((defaults_ready)); }
}

# For an image's part: a settings database and a session bus of their own, which gsettings and dconf then write
# to as they would to yours. The bus starts after the variables are set: it starts dconf's writer, which takes
# the place of its database from them. GNOME's file access (gvfs) stays out of it: on such a bus it would start
# too, and mount a folder of its own inside the run's temporary one, in an OS installer's new system.
start_defaults() {
	local bus
	command -v dbus-daemon >/dev/null && command -v dconf >/dev/null || return 1
	mkdir -p "$defaults_dir" "$tmp_dir/run"
	chmod 700 "$tmp_dir/run"
	printf 'user-db:user\n' >"$defaults_dir/profile"
	export XDG_CONFIG_HOME=$defaults_dir XDG_RUNTIME_DIR=$tmp_dir/run DCONF_PROFILE=$defaults_dir/profile
	export GIO_USE_VFS=local GVFS_DISABLE_FUSE=1
	unset DISPLAY WAYLAND_DISPLAY
	bus=$(dbus-daemon --session --fork --print-address=1 --print-pid=1) || return 1
	export DBUS_SESSION_BUS_ADDRESS=${bus%%$'\n'*}
	defaults_bus=${bus##*$'\n'}
	defaults_ready=1
}

# Stop the settings bus, and wait for it to go: what it started (dconf's writer) goes with it, and writes
# nothing more into the temporary folder that is deleted next.
stop_defaults() {
	local tries=0
	[[ -n $defaults_bus ]] || return 0
	kill "$defaults_bus" 2>/dev/null || return 0
	while kill -0 "$defaults_bus" 2>/dev/null && ((++tries <= 20)); do
		sleep 0.1
	done
}

# Publish the settings collected so far as the defaults of every user: a keyfile in a system database of the
# toolbox's own, which the profile of every user reads after their own settings. Its name has no hyphen: dconf
# tells running apps of a change at a D-Bus path made from the name, and a hyphen is no part of such a path.
publish_defaults() {
	local keyfile=$dconf_dir/db/linux_toolbox.d/00-defaults profile=$dconf_dir/profile/user settings
	# Unpacked as root, an extension's files keep the owner its archive names, and its metadata.json is root's
	# alone: GNOME Shell starts it only for a user who can read them, and no user should be able to change them.
	if [[ -d $data_home/gnome-shell/extensions ]]; then
		((EUID != 0)) || chown -R root:root "$data_home/gnome-shell/extensions"
		chmod -R u=rwX,go=rX "$data_home/gnome-shell/extensions"
	fi
	# gnome-extensions leaves a file manager's notes about the folder it unpacked into.
	rm -rf -- "$data_home/gvfs-metadata"
	settings=$(dconf dump /)
	[[ -n $settings ]] || return 0
	mkdir -p "${keyfile%/*}" "${profile%/*}"
	printf '%s\n' '# Written by linux-toolbox (install-desktop.sh): the defaults of every user. Your own settings win.' \
		"$settings" >"$keyfile"
	[[ -e $profile ]] || echo user-db:user >"$profile"
	grep -Fqx system-db:linux_toolbox "$profile" || echo system-db:linux_toolbox >>"$profile"
	dconf update "$dconf_dir/db"
	ok "Desktop settings published as every user's defaults"
}

# Fixes to Dhruva that wait in pull requests at github.com/NarkAgni/dhruva, as each request's diff under a
# "fix:" line that names it. The gnome step puts them into the installed Dhruva, and passes over a fix that
# is there already, as it is once a release of Dhruva has it: take a fix out of here when its request is
# merged and released. Extension Manager's next update of Dhruva writes over them; the step's state then says
# how many are to apply again.
dhruva_fix_names=() dhruva_fix_diffs=()
while IFS= read -r line; do
	if [[ $line == 'fix: '* ]]; then
		dhruva_fix_names+=("${line#fix: }")
		dhruva_fix_diffs+=('')
	else
		dhruva_fix_diffs[-1]+=$line$'\n'
	fi
done <<'DHRUVA_FIXES'
fix: Empty Trash in the Recycle Bin's right-click menu (pull request 171)
diff --git a/src/ui/context-menu/AppContextMenu.js b/src/ui/context-menu/AppContextMenu.js
index 1578311..046d9ba 100644
--- a/src/ui/context-menu/AppContextMenu.js
+++ b/src/ui/context-menu/AppContextMenu.js
@@ -324,7 +324,8 @@ export default class AppContextMenu {
             addSeparator(this.panel);
         }

-        if ((this.app.get_id ? this.app.get_id() : '') === 'dhruva-module-recycle-bin') {
+        const appId = this.app.get_id ? this.app.get_id() : '';
+        if (appId === 'dhruva-module-recycle-bin' || appId === 'dhruva-sys-trash' || (this.buttonActor && this.buttonActor._isTrash)) {
             attachTrashActions(this);
         }

fix: sharp icons while hover zoom is on (pull request 173)
diff --git a/src/ui/dock/DockItemBuilder.js b/src/ui/dock/DockItemBuilder.js
index 7ac039f..77a104f 100644
--- a/src/ui/dock/DockItemBuilder.js
+++ b/src/ui/dock/DockItemBuilder.js
@@ -188,7 +188,10 @@ export function buildAppButton(dockUI, app, isRunning, finalActiveWindows, isFoc
     appBox.set_pivot_point(0.5, 0.5);

     const actualMaxZoom = hoverZoom ? (1.0 + (zoomFactor - 1.0) * 2.0) : 1.0;
-    const renderSize = Math.ceil(iconSize * actualMaxZoom);
+    // Load the zoomed copy at twice its largest on-screen size. A texture of exactly
+    // that size is resampled at a near 1:1 ratio on every frame of the zoom, which
+    // smears icons the theme can scale to any size (256px, SVG or a single pixmap).
+    const renderSize = Math.ceil(iconSize * actualMaxZoom * 2.0);
     const icon = app.create_icon_texture(iconSize);
     icon.set_size(iconSize, iconSize);

diff --git a/src/ui/modules/AppGridModule.js b/src/ui/modules/AppGridModule.js
index 80185d4..d8047f2 100644
--- a/src/ui/modules/AppGridModule.js
+++ b/src/ui/modules/AppGridModule.js
@@ -57,7 +57,9 @@ export function buildAppGridModule(dockUI, iconSize, actualMaxZoom) {
     }

     const gridIconSize = Math.floor(iconSize * scaleMultiplier);
-    const gridRenderSize = Math.ceil(gridIconSize * actualMaxZoom);
+    // Twice the largest on-screen size, so the zoomed copy is always downscaled
+    // from a larger texture (see buildAppButton in DockItemBuilder.js).
+    const gridRenderSize = Math.ceil(gridIconSize * actualMaxZoom * 2.0);
     const gridColor = Settings.gridIconColor || '#ffffff';

     let gridIcon;
diff --git a/src/ui/modules/DockModules.js b/src/ui/modules/DockModules.js
index d6f7fcb..6bebe98 100644
--- a/src/ui/modules/DockModules.js
+++ b/src/ui/modules/DockModules.js
@@ -166,7 +166,9 @@ export function buildModules(dockUI, iconSize) {
         const isCustomFile = isString && !isEmoji && (iconOrName.startsWith('/') || iconOrName.startsWith('file://'));

         const modIconSize = (isString && iconOrName.startsWith('user-trash')) ? Math.floor(iconSize * 0.95) : iconSize;
-        const renderSize = Math.ceil(modIconSize * actualMaxZoom);
+        // Twice the largest on-screen size, so the zoomed copy is always downscaled
+        // from a larger texture (see buildAppButton in DockItemBuilder.js).
+        const renderSize = Math.ceil(modIconSize * actualMaxZoom * 2.0);

         let iconActor;

fix: scroll volume on the Music Pill (pull request 174)
diff --git a/src/ui/modules/music/MusicPlayerService.js b/src/ui/modules/music/MusicPlayerService.js
index 4502ca7..4a1cdca 100644
--- a/src/ui/modules/music/MusicPlayerService.js
+++ b/src/ui/modules/music/MusicPlayerService.js
@@ -564,9 +564,41 @@ export const MusicPlayerService = GObject.registerClass({
         }

         changeVolume(step) {
-            const current = this._cachedProperty('Volume');
-            const currentVol = current ? current.unpack() : 0.5;
-            this._setPlayerProperty('Volume', new GLib.Variant('d', Math.max(0.0, Math.min(1.0, currentVol + step))));
+            if (!this._playerProxy || !this._cancellable) return;
+
+            // Some players (Firefox) never emit PropertiesChanged for Volume,
+            // so the proxy cache goes stale. Read the live value before each
+            // step, and batch notches that arrive while a read is in flight.
+            this._pendingVolumeStep = (this._pendingVolumeStep || 0) + step;
+            if (this._volumeQueryInFlight) return;
+            this._volumeQueryInFlight = true;
+
+            const busName = this._activePlayerBus;
+            this._playerProxy.call(
+                'org.freedesktop.DBus.Properties.Get',
+                new GLib.Variant('(ss)', [MPRIS_INTERFACE, 'Volume']),
+                Gio.DBusCallFlags.NONE,
+                1000,
+                this._cancellable,
+                (proxy, res) => {
+                    this._volumeQueryInFlight = false;
+                    const totalStep = this._pendingVolumeStep || 0;
+                    this._pendingVolumeStep = 0;
+
+                    let currentVol;
+                    try {
+                        [currentVol] = proxy.call_finish(res).recursiveUnpack();
+                    } catch (_e) {
+                        const cached = this._cachedProperty('Volume');
+                        currentVol = cached ? cached.unpack() : 0.5;
+                    }
+                    if (this._isStale(busName) || !this._playerProxy) return;
+
+                    const value = new GLib.Variant('d', Math.max(0.0, Math.min(1.0, currentVol + totalStep)));
+                    this._setPlayerProperty('Volume', value);
+                    this._playerProxy.set_cached_property('Volume', value);
+                }
+            );
         }

         toggleShuffle() {
DHRUVA_FIXES

# Where one of the fixes stands in the installed Dhruva, your own copy or the one in the folder given: in, fits
# (it can go in) or neither. A fix has to match the lines it names exactly, since other lines of Dhruva look much
# like them.
dhruva_fix_state() {
	local dir
	dir=${2:-$(extension_dir dhruva@narkagni)}
	if patch -d "$dir" -p1 -R -F0 -f -s --dry-run <<<"$1" >/dev/null 2>&1; then
		echo in
	elif patch -d "$dir" -p1 -N -F0 -f -s --dry-run <<<"$1" >/dev/null 2>&1; then
		echo fits
	else
		echo neither
	fi
}

# Put the fixes into the installed Dhruva. One that does not fit is left out: that release of Dhruva changed
# the lines, with its own fix or without.
apply_dhruva_fixes() {
	local i
	[[ -d $(extension_dir dhruva@narkagni) ]] || return 0
	command -v patch >/dev/null || apt_install patch
	for i in "${!dhruva_fix_names[@]}"; do
		case $(dhruva_fix_state "${dhruva_fix_diffs[i]}") in
		fits)
			patch -d "$(extension_dir dhruva@narkagni)" -p1 -N -F0 -f -s --no-backup-if-mismatch \
				<<<"${dhruva_fix_diffs[i]}" >/dev/null
			ok "Dhruva fix applied: ${dhruva_fix_names[i]}"
			;;
		neither) notice "A fix does not fit this release of Dhruva: ${dhruva_fix_names[i]}" ;;
		esac
	done
}

# Install an extension from extensions.gnome.org, in its release for this GNOME Shell, unless it is installed:
# Extension Manager updates it from there. Sets the caller's installed=1 when it installed it.
install_extension() {
	[[ ! -d $(extension_dir "$1") ]] || return 0
	[[ $(gnome-shell --version) =~ ([0-9]+) ]] || fail "Could not read the GNOME Shell version."
	info "Installing the $1 extension..."
	fetch_url -o "$tmp_dir/extension.zip" \
		"https://extensions.gnome.org/download-extension/$1.shell-extension.zip?shell_version=${BASH_REMATCH[1]}"
	gnome-extensions install --force "$tmp_dir/extension.zip"
	ok "$1 installed"
	installed=1
}

# Have GNOME Shell start these extensions, from the next login. An extension in disabled-extensions stays off
# even when enabled-extensions has it, so it leaves that list.
enable_extensions() {
	local enabled disabled extension
	enabled=$(gsettings get org.gnome.shell enabled-extensions)
	disabled=$(gsettings get org.gnome.shell disabled-extensions)
	for extension; do
		disabled=${disabled//"'$extension', "/}
		disabled=${disabled//", '$extension'"/}
		disabled=${disabled//"'$extension'"/}
		[[ $enabled != *"'$extension'"* ]] || continue
		if [[ $enabled == '@as []' || $enabled == '[]' ]]; then
			enabled="['$extension']"
		else
			enabled="${enabled%]}, '$extension']"
		fi
	done
	gsettings set org.gnome.shell enabled-extensions "$enabled"
	gsettings set org.gnome.shell disabled-extensions "$disabled"
}

# Succeeds when one of the given extensions is installed, for you or for every user.
extension_installed() {
	local extension
	for extension; do
		[[ ! -d $(extension_dir "$extension") && ! -d $system_extensions/$extension &&
			! -d $local_extensions/$extension ]] || return 0
	done
	return 1
}

# Take out of GNOME Shell's two lists, the extensions it starts and the ones switched off, those that are not
# installed any more: Ubuntu's own once their package is gone, and any other that was removed.
forget_missing_extensions() {
	local key list extension kept joined
	for key in enabled-extensions disabled-extensions; do
		list=$(gsettings get org.gnome.shell "$key")
		kept=()
		while IFS= read -r extension; do
			! extension_installed "$extension" || kept+=("'$extension'")
		done < <(grep -o "'[^']*'" <<<"$list" | tr -d "'")
		joined=$(printf '%s, ' "${kept[@]}")
		joined="[${joined%, }]"
		[[ $list == "$joined" || $list == '@as []' ]] || gsettings set org.gnome.shell "$key" "$joined"
	done
}

# Clear the settings of extensions that are gone. Each extension keeps its own in a folder of dconf, which its
# schema names; a folder that no schema of an installed extension names is left from one that was removed. The
# folders this script fills stay: the extensions step may write one before its extension is there. With no
# schema to read at all, nothing tells which settings are in use, so every folder stays.
forget_extension_settings() {
	local root=/org/gnome/shell/extensions/ named dir cleared=()
	named=$(grep -hos "path=[\"']${root}[^/\"']*/" "$data_home"/gnome-shell/extensions/*/schemas/*.xml \
		"$system_extensions"/*/schemas/*.xml "$local_extensions"/*/schemas/*.xml \
		"${installer_override%/*}"/*.xml || true)
	[[ -n $named ]] || return 0
	while IFS= read -r dir; do
		[[ $dir == */ && $named != *"$root$dir"* && $extension_settings != *"[${dir%/}]"* ]] || continue
		dconf reset -f "$root$dir"
		cleared+=("${dir%/}")
	done < <(dconf list "$root" 2>/dev/null)
	((${#cleared[@]} == 0)) || ok "Settings of removed extensions cleared: ${cleared[*]}"
}

# Ubuntu's Tiling Assistant switches GNOME's own tiling off in your settings while it runs: Super+Left and
# Super+Right, and dragging a window to a screen edge. Removing its package leaves them off. Its settings in
# dconf are the sign that it ran here; they go too, so tiling you switch off yourself later stays off.
restore_gnome_tiling() {
	local settings=/org/gnome/shell/extensions/tiling-assistant/
	[[ -n $(dconf list "$settings" 2>/dev/null) ]] || return 0
	! extension_installed tiling-assistant@ubuntu.com tiling-assistant@leleat-on-github || return 0
	gsettings reset org.gnome.mutter edge-tiling
	gsettings reset org.gnome.mutter.keybindings toggle-tiled-left
	gsettings reset org.gnome.mutter.keybindings toggle-tiled-right
	dconf reset -f "$settings"
	ok "GNOME's own tiling is back: Super+Left, Super+Right and the screen edges"
}

# Succeeds when dconf holds every one of extension_settings, and Dhruva's Show Apps icon.
extension_settings_applied() {
	local line dir=
	command -v dconf >/dev/null || return 1
	while IFS= read -r line; do
		case $line in
		'') ;;
		\[*\]) dir=/org/gnome/shell/extensions/${line:1:-1}/ ;;
		*) [[ $(dconf read "$dir${line%%=*}") == "${line#*=}" ]] || return 1 ;;
		esac
	done <<<"$extension_settings"
	! on_ubuntu || [[ $(dconf read "$dhruva_logo_key") == "'$dhruva_logo'" ]]
}

# Add a launcher to the dock, after the ones already there. Each argument is a name to try, the first that
# is installed wins: VS Code is com.microsoft.VSCode.desktop or code.desktop depending on its version.
pin_to_dock() {
	local current name
	current=$(gsettings get org.gnome.shell favorite-apps)
	for name; do
		[[ -e $system_apps/$name || -e $user_apps/$name ]] || continue
		if [[ $current == *"'$name'"* ]]; then
			return 0
		elif [[ $current == '@as []' || $current == '[]' ]]; then
			current="['$name']"
		else
			current="${current%]}, '$name']"
		fi
		gsettings set org.gnome.shell favorite-apps "$current"
		ok "Pinned to the dock: $name"
		return 0
	done
	notice "${1%.desktop} is not installed, so it is not pinned to the dock"
}

# Put the second launcher in the dock where the first one is, as when an app replaces another; one already
# pinned elsewhere moves there. Nothing changes until the second one is installed.
replace_in_dock() {
	local current
	have_gnome && [[ -e $system_apps/$2 || -e $user_apps/$2 ]] || return 0
	current=$(gsettings get org.gnome.shell favorite-apps)
	[[ $current == *"'$1'"* ]] || return 0
	current=${current//", '$2'"/}
	current=${current//"'$2', "/}
	gsettings set org.gnome.shell favorite-apps "${current//"'$1'"/"'$2'"}"
	ok "${2%.desktop} takes ${1%.desktop}'s place in the dock"
}

unpin_from_dock() {
	local current name
	have_gnome || return 0
	current=$(gsettings get org.gnome.shell favorite-apps)
	for name; do
		current=${current//"'$name', "/}
		current=${current//", '$name'"/}
		current=${current//"'$name'"/}
	done
	gsettings set org.gnome.shell favorite-apps "$current"
}

# ---------- Status ----------
deb_version() {
	local version
	pkg_installed "$1" || {
		echo 'not installed'
		return
	}
	version=$(dpkg-query -W -f='${Version}' "$1")
	# Drop the epoch and the build suffix: 1:1.107.0-1765 reads 1.107.0.
	version=${version#*:}
	echo "${version%%[-~+]*}"
}

state_upgrade() {
	local count
	# From the package lists as last refreshed; simulating needs no root.
	count=$(apt-get -s -o Debug::NoLocking=1 upgrade 2>/dev/null | grep -c '^Inst ' || true)
	if ((count)); then echo "$count to upgrade"; else echo 'up to date'; fi
}

state_firefox() {
	local version
	version=$(dpkg-query -W -f='${Version}' firefox 2>/dev/null || true)
	if pkg_installed firefox && [[ $version != *snap* ]]; then
		if from_mozilla "$version"; then
			echo "Mozilla $(deb_version firefox)"
		else
			echo "distribution $(deb_version firefox)"
		fi
	elif command -v snap >/dev/null && snap list firefox >/dev/null 2>&1; then
		echo Snap
	else
		echo 'not installed'
	fi
}

# The Claude extension's folder is named after it and its version, for example anthropic.claude-code-2.1.353-linux-x64.
state_vscode() {
	local folders=("$HOME/.vscode/extensions/$claude_extension"-*/)
	if ! pkg_installed code; then
		echo 'not installed'
	elif [[ -d ${folders[0]} ]]; then
		echo "$(deb_version code), Claude extension"
	else
		echo "$(deb_version code), no Claude extension"
	fi
}

state_claude_desktop() {
	deb_version claude-desktop
}

# OpenAI's signing key ("Codex Linux Repository", fingerprint 3BFA0E4AE8B8CC16A2D9BA684A3B4A566C4660E4), in
# base64. OpenAI serves it at no address and publishes no fingerprint: this is the key its package
# (https://persistent.oaistatic.com/codex-app-prod/linux/deb/latest/chatgpt_amd64.deb) carries in its own
# install script, and installs to the same file. When OpenAI changes its key, this one has to follow.
chatgpt_key='mQINBGpypFUBEACi1Vvzq9pIpA6lj7chbqELuxJtVuzUzxrasa6ZU0yF4yhq7jf83YkJRHwbezBKeQyzJ5lkX0EhXS8aXxUhMAm3PFpAlwcInfKzmV7atJwvaxIw6RmdGYe9fBWKjTN/SmPIjtyxrTznZY97+TfD1AeGZpLaJ8fsnhrC+HkiN2TACiTocgpehFiP0OWK7mWZeTWnY2scpIYXP1Ro7nQv4KacmY4JacTQ7m/HM0Qej/3olhuEv2CwlMVWw57/oHhmTllfLDQOogFQyIVqaaR98y/Eu6cAabSfcsqAAZ2A8vfHYD27z28JvLO2PZEJd5ThlnX4Zqv0eIpZdBj//8Sl/MSqTshFZ1NDsRoqwdqw284X5MpnOJ4k4Sc2Se8tJxt/nCeibH3dJ504Fb1X/mnOqhCAQ6pVJz4RB5HRlFPSkxVPyag1v1m/7T4vie+OR4eqFQNz6mudrOoMmeVIfyL5fbe4cOr4fk/FyvEE2xMgkFatPqXn7vM9og+zremPCfwRAFpBPyX74VowFY7llcdaj/w8K5T8PzM14Hb3E4ZKizMluKmTvTq9WE1/eSQJLLQqXD5VmtmdUaC/VyE/1ZlIxcA1LWqvEQ327UXREvX/nHsrkKrl956WjzkiHFUTsD1NJ0dMfs+csOt8Furb5jZj+HsMmCm9jLdfz5b/4WKLPbvxIwARAQABtBZDb2RleCBMaW51eCBSZXBvc2l0b3J5iQJOBBMBCgA4FiEEO/oOSui4zBai2bpoSjtKVmxGYOQFAmpypFUCGwMFCwkIBwIGFQoJCAsCBBYCAwECHgECF4AACgkQSjtKVmxGYOSuXA/+Pmz3sIDoUUZtwIeUmWzuIU7mW3cCcyG4VAHGHG+CLHtzqzKHK6dEaAt7QP3ivz1Zg1KJ+V6Il4UZATUWQKmYVyqGpDuD9RWpTepDzO5ZLbfaAgks86mVq2L+nwf6GbF12G2NY1ad5aAr57yLZ5hDAo6F3mhbFL2ilgnRBlF1S2vYn6Dei1txB7Il33HZAN/3cljwDhu+g2Cg9xuuexX8ZBMNIcjj10hJzgQ7YvO2SqhuzF0dF4B2rMm93Ga+WoSAaMtcsUTC3t/zjE4rAf2b0OCWtnyq/JXcazvI3PorgUuq4hOChLrrOrzaBay+RPIapAPw3mn6auegqQ8J4edJ2yVyeChKC6lofbxg7nLtVRFA/inHxs9u8vndyTF4cwfsl9lN8mMBpAYv0/1NQjY1T34WR2uFnYfiIRMuOUv8isGwjrutbBwg8kbuJFTq1MuPReGzpejpBdwqwEhVunnPColdkhscFyq0zGUt8Nf203c8R/HHD89N5fLCKuUrZsJ0u91G+wO72yPilxhsiCNnOyKJpKmiayS4KKoKXdjiQhk/TWVvAWVtzIbf+k5uKIdBAqv21wTrmxPm17GXPIiATrft9ZofRqPgBKBWHlZqfZ6cJ1qiE3iFSrg6CUkPF3ugeHbwrcbrFJ1o6OJPFCn5+H5zzlTRIZ/isRKAaOxe5po='
chatgpt_repository='persistent\.oaistatic\.com/codex-app-prod/linux/deb'

# ChatGPT's version where you installed it; otherwise whether apt has OpenAI's repository.
state_chatgpt() {
	if pkg_installed chatgpt; then
		deb_version chatgpt
	elif kept_source '' "$chatgpt_repository" ChatGPT >/dev/null; then
		echo 'repository added'
	else
		echo 'no repository'
	fi
}

# The version, with the apps that are missing: "26.8.2.2, no impress".
state_libreoffice() {
	local app missing=()
	for app in "${libreoffice_apps[@]}"; do
		pkg_installed "libreoffice-$app" || missing+=("$app")
	done
	if ((${#missing[@]} == ${#libreoffice_apps[@]})); then
		echo 'not installed'
	elif ((${#missing[@]})); then
		echo "$(deb_version libreoffice-core), no ${missing[*]}"
	else
		deb_version libreoffice-core
	fi
}

# Succeeds when a file this script wrote before still changes what unattended-upgrades does.
old_unattended_left() {
	local file
	for file in "${old_unattended_files[@]}"; do
		[[ ! -e $apt_conf/$file ]] || return 0
	done
	return 1
}

# Succeeds when the Flatpak remote named (flathub) is a system-wide one, which every user installs from. Not a
# pipe: grep -q stops reading early, which pipefail would count.
have_remote() {
	grep -qx "$1" < <(flatpak remotes --system --columns=name 2>/dev/null)
}

# Print draws when GTK draws a JPEG XL file as an app icon, fails when it draws nothing, or nothing when it cannot
# tell: outside a desktop session, or without GTK 4 for Python.
gtk_jxl_icons() {
	local sample
	[[ -n ${WAYLAND_DISPLAY:-}${DISPLAY:-} ]] && command -v python3 >/dev/null || return 0
	sample=$(mktemp --suffix=.jxl) || return 0
	base64 -d <<<"$png_icons_sample" >"$sample"
	timeout 20 python3 -I -c "$png_icons_check" "$sample" 2>/dev/null || true
	rm -f -- "$sample"
}

state_software() {
	local version gtk
	if [[ -e $software_next_pin ]]; then
		version='Software Next'
	else
		version=$(deb_version gnome-software)
	fi
	if [[ $version == 'not installed' ]]; then
		echo "$version"
	elif [[ ! -e $software_next_pin ]] && ! pkg_installed gnome-software-plugin-flatpak; then
		echo "$version, no Flatpak plugin"
	elif ! have_remote flathub; then
		echo "$version, no Flathub"
	elif ! have_remote flatpark; then
		echo "$version, no FlatPark"
	elif old_unattended_left; then
		echo "$version, earlier update settings left"
	else
		gtk=$(gtk_jxl_icons)
		if [[ $gtk == draws && -e $png_icons_hook ]]; then
			echo "$version, icon conversion no longer needed"
		elif [[ $gtk != draws && ! -e $png_icons_hook ]]; then
			echo "$version, JPEG XL icons not converted"
		else
			echo "$version"
		fi
	fi
}

# The version of a Flatpak app, installed for the system or for this user, or with --system for the system alone,
# as its maker names it: "0.2.2". awk reads every line: stopping at the first match would end flatpak early,
# which pipefail would count.
flatpak_version() {
	flatpak list --app ${2:+"$2"} --columns=application,version 2>/dev/null |
		awk -F'\t' -v app="$1" '!found && $1 == app {print ($2 == "" ? "installed" : $2); found = 1} END {exit !found}'
}

state_budslink() {
	flatpak_version "$budslink" || echo 'not installed'
}

# Succeeds while any of the GNOME Software .debs is installed.
gnome_software_debs_left() {
	local package
	for package in "${gnome_software_debs[@]}"; do
		! pkg_installed "$package" || return 0
	done
	return 1
}

state_software_next() {
	local version
	if ! version=$(flatpak_version "$software_next" --system); then
		echo 'not installed'
	elif [[ ! -e $software_next_pin ]] || gnome_software_debs_left; then
		echo "$version, GNOME Software .debs left"
	else
		echo "$version"
	fi
}

state_gnome() {
	local extension dhruva fixes=0
	have_gnome || {
		echo 'GNOME not found'
		return
	}
	if pkg_installed ubuntu-session || pkg_installed gnome-shell-ubuntu-extensions; then
		echo 'Ubuntu session'
		return
	fi
	for extension in "${gnome_extensions[@]}"; do
		installed_extension_dir "$extension" >/dev/null || {
			echo 'extensions missing'
			return
		}
	done
	if command -v patch >/dev/null; then
		dhruva=$(installed_extension_dir dhruva@narkagni)
		for extension in "${dhruva_fix_diffs[@]}"; do
			[[ $(dhruva_fix_state "$extension" "$dhruva") != fits ]] || fixes=$((fixes + 1))
		done
	fi
	case $fixes in
	0) echo upstream ;;
	1) echo 'upstream, 1 Dhruva fix to apply' ;;
	*) echo "upstream, $fixes Dhruva fixes to apply" ;;
	esac
}

state_extensions() {
	local extension absent=0
	have_gnome || {
		echo 'GNOME not found'
		return
	}
	for extension in "${more_extensions[@]}"; do
		installed_extension_dir "$extension" >/dev/null || ((++absent))
	done
	if ((absent)); then
		echo "$absent to install"
	elif ! extension_settings_applied; then
		echo 'settings differ'
	else
		echo installed
	fi
}

state_look() {
	have_gnome || {
		echo 'GNOME not found'
		return
	}
	# gtk3-tema-auto is the same service, as pos-instalacao.sh named it; the look step renames it. An image's
	# part has the service there for every user.
	if [[ -e $theme_service || -e ${theme_service%/*}/gtk3-tema-auto.service || -e $system_theme_service ]] &&
		[[ $(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null) == "'Adwaita"* ]]; then
		echo applied
	else
		echo 'not applied'
	fi
}

# Yaru as the distribution packages it, Debian under one set of names and Fedora under another: the icons first,
# which the yaru step sets, then the GTK theme, the Shell theme and the sounds, which it installs and leaves for
# you to choose. On Fedora the Shell theme brings GNOME's User Themes extension, which loads it.
yaru_packages() {
	if [[ $pkg_manager == apt ]]; then
		echo yaru-theme-icon yaru-theme-gtk yaru-theme-gnome-shell yaru-theme-sound
	else
		echo yaru-icon-theme yaru-gtk3-theme yaru-gtk4-theme gnome-shell-theme-yaru yaru-sound-theme
	fi
}

state_yaru() {
	local packages package left=0
	read -ra packages <<<"$(yaru_packages)"
	if on_ubuntu; then
		echo 'Ubuntu has it'
		return
	fi
	have_gnome || {
		echo 'GNOME not found'
		return
	}
	for package in "${packages[@]}"; do
		pkg_installed "$package" || ((++left))
	done
	if ((left == ${#packages[@]})); then
		echo 'not installed'
	elif ((left)); then
		echo "$left to install"
	elif [[ $(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null) == "'Yaru"* ]]; then
		echo applied
	else
		echo 'installed, not applied'
	fi
}

# How many of the given packages are installed. One dpkg-query for all of them; it prints nothing for those it
# has never heard of.
count_installed() {
	dpkg-query -W -f='${Status}\n' "$@" 2>/dev/null | grep -cx 'install ok installed' || true
}

# Plymouth's theme, as plymouth-set-default-theme prints it; the command is in /usr/sbin, off a user's PATH.
plymouth_theme() {
	PATH=$PATH:/usr/sbin:/sbin plymouth-set-default-theme 2>/dev/null
}

# The boot screen's theme: one of your own that is set, and else Plymouth's bgrt. Your own is a folder that no
# package put there; a link is another theme's folder, as Debian's debian-theme is.
# LINUX_TOOLBOX_PLYMOUTH_THEMES stands in for Plymouth's themes folder, for the tests.
plymouth_themes=${LINUX_TOOLBOX_PLYMOUTH_THEMES:-/usr/share/plymouth/themes}
boot_theme() {
	local theme folder
	theme=$(plymouth_theme) || theme=''
	folder=$plymouth_themes/${theme:-none}
	if [[ $theme != bgrt && ! -L $folder && -f $folder/$theme.plymouth ]] &&
		! dpkg -S "$folder/$theme.plymouth" >/dev/null 2>&1; then
		echo "$theme"
	else
		echo bgrt
	fi
}

# GRUB starts this system: its settings file is there. With systemd-boot or another loader it is not.
uses_grub() { [[ -f $default_dir/grub ]]; }

state_boot() {
	local logo=logo menu='menu hidden'
	on_debian || {
		echo 'Debian only'
		return
	}
	[[ $(plymouth_theme) == "$(boot_theme)" ]] || logo='no logo'
	if ! uses_grub; then
		menu='no GRUB'
	elif [[ ! -f $grub_boot_file || $(<"$grub_boot_file") != "$grub_boot_settings" ]]; then
		menu='menu shown'
	fi
	echo "$logo, $menu"
}

state_updaters() {
	local count
	on_ubuntu || {
		echo 'Ubuntu only'
		return
	}
	count=$(count_installed "${ubuntu_updaters[@]}")
	if ((count == 0)); then
		echo removed
	elif pkg_installed gnome-software; then
		echo "$count packages to remove"
	else
		echo 'kept: no GNOME Software'
	fi
}

# The system's language is Chinese, or one of these engines is among your input sources. Any table counts: the
# table engine goes with the Chinese ones, and tables for other scripts need it.
chinese_input_used() {
	local locale=${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}
	[[ ${locale,,} != zh* ]] || return 0
	[[ $(gsettings get org.gnome.desktop.input-sources sources 2>/dev/null) =~ \'(table:|libpinyin|chewing) ]]
}

# cloud-init has no machine to set up here: it found no datasource, or it is switched off, as Ubuntu's desktop
# installer leaves it after the first boot. Elsewhere it provisions the machine, and stays.
cloud_init_unused() {
	command -v cloud-id >/dev/null || return 1
	[[ $(cloud-id 2>/dev/null) =~ ^(none|disabled)$ ]]
}

# Ubuntu's driver tool has no driver to offer for this hardware (it has them for NVIDIA graphics and some Wi-Fi
# cards), and Software & Updates, whose Additional Drivers tab it is, is not installed. The step passes sudo
# to run it with: only root reads the hardware details that some drivers are matched on.
drivers_tool_unused() {
	local drivers
	command -v ubuntu-drivers >/dev/null || return 1
	! pkg_installed software-properties-gtk || return 1
	drivers=$("$@" ubuntu-drivers list 2>/dev/null) && [[ -z $drivers ]]
}

state_debloat() {
	local count packages=("${telemetry_packages[@]}" "${unused_apps[@]}" spice-vdagent)
	on_ubuntu || {
		echo 'Ubuntu only'
		return
	}
	! cloud_init_unused || packages+=(cloud-init cloud-init-base)
	! drivers_tool_unused || packages+=(ubuntu-drivers-common)
	chinese_input_used || packages+=("${chinese_input[@]}")
	count=$(count_installed "${packages[@]}")
	if ((count)); then echo "$count packages to remove"; else echo clean; fi
}

# Every state at once, each into its own file, then printed in step order: the upgrade simulation alone takes
# most of a second.
if ((status)); then
	status_dir=$(mktemp -d)
	trap 'rm -rf -- "$status_dir"' EXIT
	for step; do
		if [[ $pkg_manager != apt && $step != yaru ]]; then
			echo 'needs apt' >"$status_dir/$step"
		else
			"state_${step//-/_}" >"$status_dir/$step" 2>/dev/null </dev/null &
		fi
	done
	wait
	for step; do
		printf '%s\t%s\n' "$step" "$(<"$status_dir/$step")"
	done
	exit 0
fi

# ---------- Steps ----------
step_upgrade() {
	info "Updating package lists..."
	apt_update sudo env LC_ALL=C
	LINUX_TOOLBOX_APT_FRESH=1
	info "Upgrading packages..."
	# --allow-downgrades: Ubuntu's firefox package (1:1snap1, an installer for the Snap) sorts above
	# Mozilla's real version, so moving to Mozilla's package is a downgrade to apt.
	apt_get upgrade -y --allow-downgrades
	# OpenSSL 3, for programs built against it, where the release's own OpenSSL is newer (Ubuntu 26.10 has libssl4).
	if ! pkg_installed libssl3t64 && pkg_available libssl3t64; then
		apt_install libssl3t64
	fi
	apt_get autoremove --purge -y
	apt_get autoclean
	ok "Packages upgraded"
}

# Each sources_<step> adds what apt needs to install that step's package: the key, the repository and its apt
# settings. It sets the caller's changed=1 when it wrote any of them.
sources_firefox() {
	local key=/etc/apt/keyrings/packages.mozilla.org.asc
	if ! kept_source mozilla.sources 'packages\.mozilla\.org/apt' Mozilla; then
		install_key https://packages.mozilla.org/apt/repo-signing-key.gpg "$key" 35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3
		write_root_file /etc/apt/sources.list.d/mozilla.sources "Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Signed-By: $key"
	fi
	# Ubuntu's firefox package only installs the Snap; Mozilla's repository wins over it.
	write_root_file /etc/apt/preferences.d/mozilla "Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000"
}

# The same as Mozilla's script on linux.firefox.com, plus background updates and a copy of the Snap profile.
step_firefox() {
	local changed=0 pack
	! user_part || copy_snap_profile
	if system_part; then
		sources_firefox
		if ((changed)) || ! pkg_installed firefox || ! from_mozilla "$(dpkg-query -W -f='${Version}' firefox)"; then
			refresh_lists
			# apt-get update succeeds even when it could not reach a repository, and the install would then take
			# the distribution's firefox package: on Ubuntu, the one that installs the Snap.
			from_mozilla "$(pkg_candidate firefox)" ||
				fail "apt has no Firefox from packages.mozilla.org; nothing was installed. Check that apt can reach it."
			# --allow-downgrades: see step_upgrade.
			apt_get install -y --allow-downgrades firefox
		fi
		ok "Firefox $(deb_version firefox) from Mozilla"
		# Debian installs Firefox ESR as its browser, and Mozilla's pin then moves it to Mozilla's ESR build: two
		# Firefoxes in the menu. GNOME takes either one (gnome-core recommends firefox-esr | firefox).
		if pkg_installed firefox-esr; then
			info "Removing Firefox ESR, which the Mozilla Firefox replaces..."
			apt_get purge -y firefox-esr
			ok "Firefox ESR removed"
		fi
		pack=$(language_pack firefox-l10n)
		[[ -z $pack ]] || apt_install "$pack"
	fi
	# Debian's dock pins Firefox ESR, which the system half removes.
	! settings_part || replace_in_dock firefox-esr.desktop firefox.desktop
}

sources_vscode() {
	local key=/etc/apt/keyrings/packages.microsoft.asc
	if ! kept_source vscode.sources 'packages\.microsoft\.com/repos/code' 'VS Code'; then
		install_key https://packages.microsoft.com/keys/microsoft.asc "$key" BC528686B50D79E339D3721CEB3E94ADBE1229CF
		write_root_file /etc/apt/sources.list.d/vscode.sources "Types: deb
URIs: https://packages.microsoft.com/repos/code
Suites: stable
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: $key"
	fi
	# Otherwise the package adds a vscode.list of its own, the same source twice.
	echo 'code code/add-microsoft-repo boolean false' | sudo debconf-set-selections
}

step_vscode() {
	local changed=0
	if system_part; then
		sources_vscode
		if ((changed)) || ! pkg_installed code; then
			refresh_lists
		fi
		apt_install code
		ok "VS Code $(deb_version code) from Microsoft"
	fi
	user_part || return 0
	# VS Code updates its extensions itself, so one already there is left as it is. The AI setup applies to the
	# Claude Code inside it.
	if [[ " $(code --list-extensions 2>/dev/null | tr '\n' ' ') " == *" $claude_extension "* ]]; then
		ok "Claude Code extension already installed"
	else
		info "Installing the Claude Code extension..."
		# The Marketplace download drops now and then (read ECONNRESET): try it three times.
		local tries=0
		until code --install-extension "$claude_extension" >/dev/null; do
			((++tries < 3)) || fail "Unable to install the Claude Code extension. Check the connection, then run this again."
			info "Trying the Claude Code extension again..."
			sleep 5
		done
		ok "Claude Code extension installed"
	fi
}

sources_claude_desktop() {
	local key=/usr/share/keyrings/claude-desktop-archive-keyring.asc
	if ! kept_source claude-desktop.sources 'downloads\.claude\.ai/claude-desktop/apt' 'Claude Desktop'; then
		# The key is checked against the fingerprint Anthropic publishes
		# (https://code.claude.com/docs/en/desktop-linux); Claude Code's repository is signed with the same key.
		# Only this machine's architecture: with arm64 listed as well, apt reads that index too, and Software,
		# given two packages of the one name, shows Claude Desktop as installed and to be updated. In apt's current
		# format, as the other repositories here: the package would write claude-desktop.list, the older one, and
		# writes none where it finds the repository in another file.
		install_key https://downloads.claude.ai/claude-desktop/key.asc "$key" 31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE
		write_root_file /etc/apt/sources.list.d/claude-desktop.sources "Types: deb
URIs: https://downloads.claude.ai/claude-desktop/apt/stable
Suites: stable
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: $key"
	fi
}

step_claude_desktop() {
	local changed=0
	sources_claude_desktop
	if ((changed)) || ! pkg_installed claude-desktop; then
		refresh_lists
	fi
	apt_install claude-desktop
	ok "Claude Desktop $(deb_version claude-desktop)"
}

sources_chatgpt() {
	local key=/usr/share/keyrings/chatgpt-archive-keyring.gpg
	if ! kept_source chatgpt.sources "$chatgpt_repository" ChatGPT; then
		if [[ ! -s $key ]]; then
			base64 -d <<<"$chatgpt_key" >"$tmp_dir/chatgpt.gpg"
			sudo install -D -m 644 "$tmp_dir/chatgpt.gpg" "$key"
			ok "OpenAI's signing key installed"
			changed=1
		fi
		write_root_file /etc/apt/sources.list.d/chatgpt.sources "Types: deb
URIs: https://persistent.oaistatic.com/codex-app-prod/linux/deb
Suites: stable
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: $key"
	fi
}

# Only the repository: ChatGPT is yours to install, and apt then updates it with the rest of the system.
# OpenAI's package finds the source and the key in the files it would write itself, and keeps them.
step_chatgpt() {
	local changed=0
	sources_chatgpt
	if ((changed)) || ! pkg_available chatgpt; then
		refresh_lists
	fi
	if pkg_installed chatgpt; then
		ok "ChatGPT $(deb_version chatgpt), updated from OpenAI's repository"
	elif pkg_available chatgpt; then
		ok "OpenAI's repository added: \"sudo apt install chatgpt\" installs ChatGPT"
	else
		notice "apt finds no ChatGPT in OpenAI's repository for this machine ($(dpkg --print-architecture))"
	fi
}

# LibreOffice's word processor, spreadsheet and slides from the distribution, which updates them with the rest
# of the system. libreoffice-gnome draws them with GTK and opens files from GNOME's network places.
# On GNOME the dock gets the Start Center with the toolbox's icon, and Writer leaves it; GNOME's Document
# Scanner (simple-scan) comes along, to scan pages into a PDF.
step_libreoffice() {
	local packages=("${libreoffice_apps[@]/#/libreoffice-}") pack
	! have_gnome || packages+=(libreoffice-gnome simple-scan)
	pack=$(language_pack libreoffice-l10n)
	[[ -z $pack ]] || packages+=("$pack")
	if system_part; then
		apt_install "${packages[@]}"
		ok "LibreOffice $(deb_version libreoffice-core): Writer, Calc and Impress"
		! pkg_installed simple-scan || ok "Document Scanner $(deb_version simple-scan)"
	fi

	settings_part && have_gnome && [[ -f $system_apps/$startcenter.desktop ]] || return 0
	mkdir -p "$user_icons/scalable/apps" "$user_apps"
	printf '%s\n' "$startcenter_icon" >"$user_icons/scalable/apps/$startcenter-custom.svg"
	# Only the launcher's own icon: its actions (Writer, Calc and the rest) name none.
	sed "/^\[Desktop Entry\]/,/^\[Desktop Action/ s/^Icon=.*/Icon=$startcenter-custom/" \
		"$system_apps/$startcenter.desktop" >"$user_apps/$startcenter.desktop"
	unpin_from_dock libreoffice-writer.desktop
	pin_to_dock "$startcenter.desktop"
}

# Add a system-wide Flatpak remote, by its name, its title and the file that describes it, where it is missing.
# The file comes through fetch_url, so an install with its downloads made beforehand needs no network for it.
add_remote() {
	local file=$tmp_dir/$1.flatpakrepo
	have_remote "$1" && return 0
	info "Adding $2..."
	fetch_url "$3" -o "$file"
	sudo flatpak remote-add --system --if-not-exists "$1" "$file"
	ok "$2 added"
}

# Flatpak from the distribution, with Flathub and FlatPark as system-wide remotes: their apps are there for every
# user, and GNOME Software lists them.
add_flatpak_remotes() {
	command -v flatpak >/dev/null || apt_install flatpak
	add_remote flathub Flathub https://dl.flathub.org/repo/flathub.flatpakrepo
	add_remote flatpark FlatPark https://dl.flatpark.org/flatpark.flatpakrepo
}

# See png_icons_content. Converts the icons there already, so they show without waiting for an apt update. Once
# GTK draws JPEG XL icons, removes the hook and its script; the icons it converted stay PNG until the next
# catalogue update unpacks them again.
png_catalog_icons() {
	local changed=0
	if [[ $(gtk_jxl_icons) == draws ]]; then
		if [[ -e $png_icons_hook || -e $png_icons_script ]]; then
			sudo rm -f -- "$png_icons_hook" "$png_icons_script"
			ok "GTK draws JPEG XL icons: the icon conversion is removed"
		fi
		return 0
	fi
	apt_install libjxl-tools
	write_root_file "$png_icons_script" "$png_icons_content"
	sudo chmod 755 "$png_icons_script"
	write_root_file "$png_icons_hook" "$png_icons_hook_content"
	sudo "$png_icons_script"
	ok "App catalogue icons converted from JPEG XL to PNG"
}

# GNOME Software from the distribution: on Ubuntu it takes the place of the App Center, a Snap that the Ubuntu
# cleanup removes. Its Recommends bring the plugin that lists and updates apt packages; the Flatpak plugin adds
# Flatpak apps, from Flathub and FlatPark, set up for every user. Flathub for one account alone, beside the
# system-wide one, is left to that account: the image part cannot add it, and nothing here needs it.
# unattended-upgrades goes back to the distribution's settings.
step_software() {
	local file
	if system_part; then
		# With Software Next in their place, the .debs stay out: their pin would refuse them anyway.
		[[ -e $software_next_pin ]] || apt_install gnome-software gnome-software-plugin-flatpak
		add_flatpak_remotes
		if old_unattended_left; then
			for file in "${old_unattended_files[@]}"; do
				sudo rm -f -- "$apt_conf/$file"
			done
			ok "unattended-upgrades is back to the distribution's settings"
		fi
		png_catalog_icons
		if [[ -e $software_next_pin ]]; then
			ok "Flathub and FlatPark for Software Next"
		else
			ok "GNOME Software $(deb_version gnome-software) with Flatpak, Flathub and FlatPark"
		fi
	fi
}

# Software Next is GNOME Software built as a Flatpak, from FlatPark, installed for every user in place of the
# GNOME Software .debs. It installs apt updates through PackageKit and firmware through fwupd, so those stay, with
# Flatpak, marked as installed by hand: with the .debs gone, autoremove would take them. Software Next goes in
# first, so a failed download leaves GNOME Software as it was; then the .debs are purged and pinned out. On Debian
# that takes the gnome-core metapackage too, and what gnome-core installed stays. Inside an OS installer, which
# runs the system part in a chroot, Linux does not let Flatpak set up the sandbox that unpacks Software Next's
# extra data: GNOME Software stays, and the item waits for a run on the installed system.
step_software_next() {
	local changed=0 keep=() package
	if system_part; then
		add_flatpak_remotes
		apt_install packagekit
		for package in flatpak packagekit fwupd; do
			! pkg_installed "$package" || keep+=("$package")
		done
		((${#keep[@]} == 0)) || sudo apt-mark manual "${keep[@]}" >/dev/null
		if ! flatpak_version "$software_next" --system >/dev/null; then
			if in_chroot; then
				notice "Software Next is left for a run on the installed system: Flatpak cannot set up its sandbox inside the installer"
				return 0
			fi
			info "Installing Software Next from FlatPark..."
			sudo flatpak install --system --noninteractive flatpark "$software_next"
		fi
		purge_and_block "${software_next_pin##*/}" "${gnome_software_debs[@]}"
		ok "Software Next $(flatpak_version "$software_next" --system) from FlatPark in place of GNOME Software"
	fi
}

# Succeeds inside a chroot, such as an OS installer's: ischroot comes with Debian and Ubuntu.
in_chroot() {
	command -v ischroot >/dev/null && ischroot
}

# BudsLink shows the battery of Bluetooth earbuds and their case, and sets their noise control. It is a Flatpak
# from Flathub, by the maker of the Bluetooth Battery Meter extension, installed for every user; GNOME Software
# updates it with the other Flatpak apps. A copy already installed, for the system or for this user, stays.
step_budslink() {
	if system_part; then
		add_flatpak_remotes
		if ! flatpak_version "$budslink" >/dev/null; then
			info "Installing BudsLink from Flathub..."
			sudo flatpak install --system --noninteractive flathub "$budslink"
		fi
		ok "BudsLink $(flatpak_version "$budslink")"
	fi
}

# Ubuntu's additions to GNOME Shell give way to GNOME's own: the Dhruva dock and AppIndicator from
# extensions.gnome.org (updated by Extension Manager) replace the Ubuntu Dock and Ubuntu AppIndicators, and
# the GNOME session replaces the Ubuntu session. gnome-shell-ubuntu-extensions cannot go alone: the Ubuntu
# session and the ubuntu-desktop metapackages depend on it, so they go with it.
step_gnome() {
	local extension installed=0
	have_gnome || {
		notice "GNOME Shell not found; nothing to change"
		return 0
	}
	if system_part; then
		# Without the GNOME session, removing the Ubuntu one would leave none to log in to.
		apt_install gnome-session
		command -v dconf >/dev/null || apt_install dconf-cli
		if pkg_available gnome-shell-extension-manager; then
			apt_install gnome-shell-extension-manager
		else
			notice "Extension Manager is not packaged here; extensions update from extensions.gnome.org instead"
		fi
	fi
	! settings_part || gnome_user_setup
	if system_part; then
		# The Ubuntu session and Ubuntu's extensions are there on Ubuntu alone: elsewhere there is nothing to
		# remove or to block.
		if on_ubuntu; then
			# apt takes the ubuntu-desktop metapackages with them; purge_and_block keeps what those installed.
			purge_and_block linux-toolbox-no-ubuntu-shell.pref gnome-shell-ubuntu-extensions ubuntu-session
		else
			unblock linux-toolbox-no-ubuntu-shell.pref
		fi
		# What the Ubuntu session leaves behind. Tiling Assistant handled Super+Up and Super+Down there, so
		# nobody missed the two shortcuts the installer's setting clears.
		if [[ -e $installer_override ]]; then
			sudo rm -f "$installer_override"
			sudo glib-compile-schemas "${installer_override%/*}"
			ok "Super+Up maximizes a window again, and Super+Down restores it"
		fi
	fi
	if user_part; then
		restore_gnome_tiling
		forget_missing_extensions
		forget_extension_settings
	fi
	ok "Upstream GNOME Shell set up"
	! user_part || notice "Log out and back in to use the GNOME session."
}

# The user half of step_gnome: the dock and AppIndicator, and the GNOME session as the one you log in to. An
# image's part chooses no session: each account has its own, and Debian has only GNOME's.
gnome_user_setup() {
	for extension in "${gnome_extensions[@]}"; do
		install_extension "$extension"
	done
	apply_dhruva_fixes
	enable_extensions "${gnome_extensions[@]}"

	if ! user_part; then
		:
	elif gdbus call --system --dest org.freedesktop.Accounts \
		--object-path "/org/freedesktop/Accounts/User$(id -u)" \
		--method org.freedesktop.Accounts.User.SetSession gnome >/dev/null 2>&1; then
		ok "GNOME is the session you log in to"
	else
		notice "Could not choose the session: on the login screen, pick GNOME from the gear button."
	fi
	# Ubuntu's settings name its own session as the one gnome-session starts when it is told none.
	gnome_set org.gnome.desktop.session session-name gnome
}

# More extensions, and the settings of these and of the gnome step's: the dock's wait in dconf where that step
# has not installed it. Vitals is installed but left as it is, off unless you turned it on.
step_extensions() {
	local extension enable=() installed=0
	have_gnome || {
		notice "GNOME Shell not found; nothing to change"
		return 0
	}
	if system_part; then
		command -v dconf >/dev/null || apt_install dconf-cli
	fi
	settings_part || return 0
	for extension in "${more_extensions[@]}"; do
		install_extension "$extension"
		[[ " ${off_extensions[*]} " == *" $extension "* ]] || enable+=("$extension")
	done
	enable_extensions "${enable[@]}"
	dconf load /org/gnome/shell/extensions/ <<<"$extension_settings"
	# Ubuntu's logo is for Ubuntu: elsewhere the button keeps the icon Dhruva draws.
	if on_ubuntu; then
		mkdir -p "${dhruva_logo%/*}"
		printf '%s\n' "$dhruva_logo_svg" >"$dhruva_logo"
		dconf write "$dhruva_logo_key" "'$dhruva_logo'"
	fi
	ok "Extension settings applied"
	((! installed)) || ! user_part || notice "Log out and back in to start the extensions just installed."
}

step_look() {
	local css=$HOME/.config/gtk-4.0/gtk.css css_text light dark uid gid home dir file library='' accent=0 variant rules
	local follows=''
	have_gnome || {
		notice "GNOME Shell not found; nothing to change"
		return 0
	}
	if system_part; then
		# Adwaita-dark for GTK 3 apps, which gtk3-theme-auto (below) switches to in dark style. Without it they
		# stay light: GTK 3 has no Adwaita-dark of its own, and on Debian nothing else installs it.
		apt_install gnome-themes-extra
		# Ubuntu's wallpaper, for light and dark style and the lock screen.
		! pkg_available ubuntu-wallpapers || apt_install ubuntu-wallpapers
		# On Ubuntu, Yaru icons and the orange accent stay; another distribution keeps its own icons and
		# accent.
		if on_ubuntu && pkg_available yaru-theme-icon; then
			apt_install yaru-theme-icon
			sudo apt-mark manual yaru-theme-icon >/dev/null
		fi
		# Yaru's GTK theme, Shell theme and sounds are data files that nothing here uses once the settings below
		# name Adwaita. They stay installed and installable, on Ubuntu and on Debian, which packages them too:
		# earlier versions purged and blocked them.
		unblock linux-toolbox-no-yaru.pref
	fi
	settings_part || return 0
	light=/usr/share/backgrounds/warty-final-ubuntu.png dark=/usr/share/backgrounds/ubuntu-wallpaper-d.png
	if [[ -f $light && -f $dark ]]; then
		gsettings set org.gnome.desktop.background picture-uri "file://$light"
		gsettings set org.gnome.desktop.background picture-uri-dark "file://$dark"
		gsettings set org.gnome.desktop.screensaver picture-uri "file://$dark"
		ok "Ubuntu wallpaper set"
	fi

	# Minimize, maximize and close (upstream GNOME shows close only), set close together in GTK 4 apps as Yaru does.
	gsettings set org.gnome.desktop.wm.preferences button-layout 'appmenu:minimize,maximize,close'
	# Super+D hides every window and shows the desktop, as Windows does with Super+D.
	gsettings set org.gnome.desktop.wm.keybindings show-desktop "['<Super>d']"
	ok "Super+D shows the desktop"
	css_text='/* linux-toolbox: window buttons set close together, as in Ubuntu'"'"'s Yaru */
windowcontrols {
  border-spacing: 0;
}
windowcontrols > button {
  margin: 0 1px;
}'
	# gtk.css is a file of each account, which GTK 4 reads from no folder of the system. An image's part writes
	# it where a new account's home is copied from, and into the home of each account that is there already
	# and has none (an OS installer creates its user before it runs this): a gtk.css of their own is kept.
	if image_part; then
		css=$image_root/etc/skel/.config/gtk-4.0/gtk.css
		mkdir -p "${css%/*}"
		printf '%s\n' "$css_text" >"$css"
		while IFS=: read -r _ _ uid gid _ home _; do
			[[ $uid =~ ^[0-9]+$ && $gid =~ ^[0-9]+$ && $uid -ge 1000 && $uid -lt 60000 ]] || continue
			[[ $home == /* && -d $image_root$home ]] || continue
			css=$image_root$home/.config/gtk-4.0/gtk.css
			[[ ! -e $css && ! -L $css ]] || continue
			# The folders and the file are the account's own, as if it had made them.
			for dir in "${css%/*/*}" "${css%/*}"; do
				[[ -d $dir ]] || {
					mkdir "$dir"
					((EUID != 0)) || chown "$uid:$gid" "$dir"
				}
			done
			printf '%s\n' "$css_text" >"$css"
			((EUID != 0)) || chown "$uid:$gid" "$css"
		done < <(cat "$image_root/etc/passwd" 2>/dev/null)
		ok "Minimize, maximize and close buttons"
	elif [[ ! -e $css || $(<"$css") == "$css_text" ]] || confirm "$css has other content. Replace it (backup in $css.bak)?"; then
		[[ ! -e $css || $(<"$css") == "$css_text" ]] || backup_file "$css"
		mkdir -p "${css%/*}"
		printf '%s\n' "$css_text" >"$css"
		ok "Minimize, maximize and close buttons"
	else
		notice "Kept $css"
	fi

	# GTK 3 apps do not follow GNOME's accent colour either. Their Adwaita is inside GTK 3's library: the rules
	# that carry its blue go from there into two files, light and dark, which the service below has GTK 3 read
	# with the accent's colour. They are those of the GTK 3 installed now; a run of this step writes them again.
	for file in "$image_root$system_usr"/lib/*/libgtk-3.so.0 "$image_root$system_usr"/lib64/libgtk-3.so.0 \
		"$image_root$system_usr"/lib/libgtk-3.so.0; do
		[[ ! -f $file ]] || {
			library=$file
			break
		}
	done
	if [[ -n $library ]] && command -v gresource >/dev/null; then
		accent=1
		mkdir -p "$accent_rules"
		for variant in '' -dark; do
			if rules=$(gresource extract "$library" "/org/gtk/libgtk/theme/Adwaita/gtk-contained$variant.css" 2>/dev/null |
				gtk3_accent_rules); then
				printf '%s\n' "$rules" >"$accent_rules/gtk3-accent$variant.css"
			else
				accent=0
			fi
		done
	fi
	((accent)) || notice "GTK 3's Adwaita could not be read; GTK 3 apps keep their blue whatever the accent colour"

	# GTK 3 apps do not follow GNOME's light/dark style by themselves (Ubuntu's own settings switched Yaru
	# and Yaru-dark). This user service switches Adwaita and Adwaita-dark whenever the style changes, and gives
	# them the accent colour whenever that changes: yours, or in an image's part one that systemd starts for
	# every user who logs in to a desktop. The colour goes into a file of its own beside your gtk.css for GTK 3,
	# which gets one line that asks for it, the first time the accent is another than blue. A GTK 3 app takes
	# the colour when it starts; one in a Flatpak sandbox does not read these files.
	mkdir -p "${theme_program%/*}" "${theme_service%/*}"
	cat >"$theme_program" <<'EOF'
#!/bin/sh
# GTK 3 apps follow GNOME's light/dark style and its accent colour (written by linux-toolbox).
css_dir=${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0
import='@import url("linux-toolbox-accent.css");'
apply() {
	case "$(gsettings get org.gnome.desktop.interface color-scheme)" in
	"'prefer-dark'") theme=Adwaita-dark rules=gtk3-accent-dark.css ;;
	*) theme=Adwaita rules=gtk3-accent.css ;;
	esac
	[ "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'$theme'" ] ||
		gsettings set org.gnome.desktop.interface gtk-theme "$theme"
	# GNOME's accent colours, as its GTK 4 apps draw them. Blue is the theme's own, and so is the colour of a
	# GNOME that has no such setting.
	case "$(gsettings get org.gnome.desktop.interface accent-color 2>/dev/null)" in
	"'teal'") colour='#2190a4' ;;
	"'green'") colour='#3a944a' ;;
	"'yellow'") colour='#c88800' ;;
	"'orange'") colour='#ed5b00' ;;
	"'red'") colour='#e62d42' ;;
	"'pink'") colour='#d56199' ;;
	"'purple'") colour='#9141ac' ;;
	"'slate'") colour='#6f8396' ;;
	*) colour= ;;
	esac
	# The theme's rules with a name for the colour, as linux-toolbox wrote them: yours, or every user's.
	file=
	for dir in "${XDG_DATA_HOME:-$HOME/.local/share}" /usr/local/share; do
		[ -n "$file" ] || [ ! -f "$dir/linux-toolbox/$rules" ] || file=$dir/linux-toolbox/$rules
	done
	if [ -n "$colour" ] && [ -n "$file" ]; then
		text="/* linux-toolbox: GTK 3 apps in GNOME's accent colour; written again when it or the style changes */
@import url(\"$file\");
@define-color linux_toolbox_accent $colour;"
	elif [ -e "$css_dir/linux-toolbox-accent.css" ]; then
		text='/* linux-toolbox: GTK 3 apps in their own blue; written again when the accent colour changes */'
	else
		return 0
	fi
	[ "$(cat "$css_dir/linux-toolbox-accent.css" 2>/dev/null)" = "$text" ] || {
		mkdir -p "$css_dir"
		printf '%s\n' "$text" >"$css_dir/linux-toolbox-accent.css"
	}
	# GTK 3 reads gtk.css: its first line asks for that file, and the rest of it stays as it is.
	[ -z "$colour" ] || grep -qxF "$import" "$css_dir/gtk.css" 2>/dev/null || {
		rest=$(cat "$css_dir/gtk.css" 2>/dev/null)
		printf '%s\n' "$import" ${rest:+"$rest"} >"$css_dir/gtk.css"
	}
}
apply
gsettings monitor org.gnome.desktop.interface | while read -r key _; do
	case $key in
	color-scheme: | accent-color:) apply ;;
	esac
done
EOF
	chmod 755 "$theme_program"
	cat >"$theme_service" <<EOF
[Unit]
Description=GTK 3 apps follow GNOME's light/dark style and accent colour
PartOf=graphical-session.target
After=graphical-session.target$theme_condition

[Service]
ExecStart=$theme_exec
Restart=on-failure

[Install]
WantedBy=graphical-session.target
EOF
	# pos-instalacao.sh, which this step comes from, named the same service gtk3-tema-auto.
	if [[ -e ${theme_service%/*}/gtk3-tema-auto.service ]]; then
		systemctl --user disable --now gtk3-tema-auto.service >/dev/null 2>&1 || true
		rm -f -- "${theme_service%/*}/gtk3-tema-auto.service" "$HOME/.local/bin/gtk3-tema-auto"
	fi
	if image_part; then
		# For every user, from their next login: the link goes into /etc/systemd/user.
		systemctl ${image_root:+--root="$image_root"} --global enable gtk3-theme-auto.service 2>/dev/null
	elif systemctl --user daemon-reload 2>/dev/null; then
		systemctl --user enable gtk3-theme-auto.service 2>/dev/null
		# Restart, so the theme that matches the current style applies now.
		systemctl --user restart gtk3-theme-auto.service
	else
		notice "No user session bus; the theme service starts at your next login"
	fi

	! on_ubuntu || ! pkg_installed yaru-theme-icon || gnome_set org.gnome.desktop.interface icon-theme Yaru-dark
	# The Ubuntu logo that this step linked onto Dash to Dock's Show Apps button before; Dhruva draws its own.
	[[ ! -d $user_icons ]] || find "$user_icons" -type l -name 'view-app-grid-user-symbolic.*' -delete
	! on_ubuntu || gnome_set org.gnome.desktop.interface accent-color orange
	((! accent)) || follows=' and the accent colour'
	if on_ubuntu; then
		ok "Adwaita following light/dark$follows, Yaru icons, orange accent"
	else
		ok "Adwaita following light/dark$follows"
	fi

	pin_to_dock firefox.desktop
	# An image has no Claude Desktop unless its list of items names it, so there it is pinned only when there.
	image_part && [[ ! -e $system_apps/com.anthropic.Claude.desktop ]] ||
		pin_to_dock com.anthropic.Claude.desktop
	pin_to_dock com.microsoft.VSCode.desktop code.desktop
}

# The maker's logo and a hidden GRUB menu, as Ubuntu and Fedora start. -R rebuilds the initramfs, which carries
# the theme. A system that GRUB does not start keeps its own kernel options: splash goes there by hand.
# Ubuntu's look where it is not the distribution's own: Yaru's icons and the orange accent, which the look step
# keeps on Ubuntu. Debian and Fedora package Yaru themselves. Its GTK theme, Shell theme and sounds are installed
# too and not set: the look step's Adwaita stays, as it does on Ubuntu. It is a matter of taste, so no
# install takes it by itself (install.sh starts it unchecked in every scope).
step_yaru() {
	local packages package icons missing=()
	read -ra packages <<<"$(yaru_packages)"
	icons=${packages[0]}
	if on_ubuntu; then
		notice "Yaru is Ubuntu's own look; the GNOME look step keeps it"
		return 0
	fi
	have_gnome || {
		notice "GNOME Shell not found; nothing to change"
		return 0
	}
	if system_part; then
		# The block that earlier versions put on Yaru's themes, where the look step has not run since.
		[[ $pkg_manager != apt ]] || unblock linux-toolbox-no-yaru.pref
		for package in "${packages[@]}"; do
			pkg_installed "$package" || missing+=("$package")
		done
		if ((${#missing[@]})); then
			info "Installing ${missing[*]}..."
			if [[ $pkg_manager == apt ]]; then
				for package in "${missing[@]}"; do
					pkg_available "$package" || fail "$distro_name has no $package package."
				done
				apt_get install -y "${missing[@]}"
			else
				sudo dnf install -y -q "${missing[@]}"
			fi
			ok "Yaru installed: icons, GTK theme, Shell theme and sounds"
		fi
	fi
	user_part || return 0
	pkg_installed "$icons" || {
		notice "$icons is not installed yet; the icons and accent stay as they are"
		return 0
	}
	gnome_set org.gnome.desktop.interface icon-theme Yaru-dark
	gnome_set org.gnome.desktop.interface accent-color orange
	ok "Yaru icons and the orange accent set"
}

step_boot() {
	local changed=0 theme
	on_debian || {
		notice "The boot screen is for Debian; $distro_name has its own"
		return 0
	}
	apt_install plymouth plymouth-themes
	theme=$(boot_theme)
	if [[ $(plymouth_theme) != "$theme" ]]; then
		info "Setting the maker's logo as the boot screen and rebuilding the initramfs..."
		sudo plymouth-set-default-theme -R "$theme"
		ok "Boot screen set to the maker's logo"
	fi
	if ! uses_grub; then
		notice "GRUB does not start this system: add splash to the kernel options for the logo to show"
		return 0
	fi
	write_root_file "$grub_boot_file" "$grub_boot_settings"
	if ((changed)); then
		sudo update-grub
	fi
	ok "GRUB menu hidden: press Esc while the system starts to see it"
}

# Ubuntu's own updaters give way to GNOME Software. Without it they are the only window that shows updates, so
# they stay.
step_updaters() {
	on_ubuntu || {
		notice "The updater cleanup is for Ubuntu; nothing to change on $distro_name"
		return 0
	}
	if ! pkg_installed gnome-software; then
		notice "GNOME Software is not installed, so Ubuntu's Software Updater stays; tick GNOME Software too"
		return 0
	fi
	purge_and_block linux-toolbox-no-ubuntu-updaters.pref "${ubuntu_updaters[@]}"
	apt_get autoremove --purge -y
	ok "Ubuntu's updaters removed; GNOME Software shows the updates"
}

# Telemetry, crash reports, packages for servers and VMs, apps a desktop does not use, and unused input methods.
step_debloat() {
	local packages=("${telemetry_packages[@]}")
	on_ubuntu || {
		notice "The desktop cleanup is for Ubuntu; nothing to change on $distro_name"
		return 0
	}
	# The Help app goes below; its launcher leaves your dock.
	! user_part || unpin_from_dock org.gnome.Yelp.desktop
	system_part || return 0
	# On a virtual machine the SPICE agent shares the clipboard and resizes the screen.
	if [[ $(systemd-detect-virt --vm 2>/dev/null || true) == none ]]; then
		packages+=(spice-vdagent)
	fi
	! cloud_init_unused || packages+=(cloud-init cloud-init-base)
	if drivers_tool_unused sudo; then
		packages+=(ubuntu-drivers-common)
	elif pkg_installed ubuntu-drivers-common; then
		notice "Ubuntu's driver tool stays: it has drivers for this hardware, or Software & Updates uses it"
	fi
	purge_and_block linux-toolbox-no-telemetry.pref "${packages[@]}"
	# Left behind by dpkg: the installer's cloud-init settings, old logs and crash reports.
	if ! pkg_installed cloud-init; then
		sudo rm -rf /etc/cloud /var/lib/cloud /var/log/cloud-init.log /var/log/cloud-init-output.log
	fi
	sudo rm -rf /var/lib/apport /var/crash

	purge_and_block linux-toolbox-no-unused-apps.pref "${unused_apps[@]}"

	if chinese_input_used; then
		notice "Chinese input is in use here; its packages stay"
	else
		purge_and_block linux-toolbox-no-chinese-input.pref "${chinese_input[@]}"
	fi

	apt_get autoremove --purge -y
	apt_get autoclean
	ok "Desktop cleaned up"
}

command -v curl >/dev/null || apt_install curl
mkdir -p "$HOME/.cache"
tmp_dir=$(mktemp -d "$HOME/.cache/linux-toolbox.XXXXXX")
defaults_bus=
trap 'stop_defaults; rm -rf "$tmp_dir"' EXIT
if [[ $mode == snap-profile ]]; then
	copy_snap_profile
	exit 0
fi
# Every repository first, so that the first update of apt's lists reads them all. The user part adds none.
changed=0
for step; do
	! system_part || ! declare -F "sources_${step//-/_}" >/dev/null || "sources_${step//-/_}"
done
# The catalogues that list those repositories' apps in Software are the work of app-catalogs.sh. install.sh runs
# it after this script's --sources. Run on its own, this script runs the one beside it.
app_catalogs=$(dirname -- "${BASH_SOURCE[0]:-/}")/app-catalogs.sh
! system_part || [[ ! -f $app_catalogs ]] || bash "$app_catalogs" "$@"
[[ $mode != sources ]] || exit 0
# An image's part collects the settings of the steps, and publishes them once every step has run. The tools for
# that come with GNOME; without them the steps set up the system alone.
if image_part && have_gnome; then
	command -v dconf >/dev/null || apt_install dconf-cli
	start_defaults || notice "No settings bus here (dbus-daemon, dconf): the desktop's defaults are left as they are"
fi
for step; do
	"step_${step//-/_}"
done
! image_part || ((! defaults_ready)) || publish_defaults
