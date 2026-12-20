#!/usr/bin/env bash
# Desktop setup for GNOME on apt systems (made on Ubuntu 26.10): apps from their makers' signed apt repositories,
# the upstream GNOME Shell session and extensions, the Adwaita look, and a cleanup of what a desktop does not use.
# Usage: install-desktop.sh [--status | --sources] [STEP...]   (no step means all, in this order)
#        install-desktop.sh --snap-profile
#   upgrade         apt upgrade, then autoremove and autoclean
#   firefox         Firefox .deb from Mozilla with the language pack for your locale, updated by
#                   unattended-upgrades; copies the Snap profile
#   vscode          VS Code .deb from Microsoft, updated by unattended-upgrades, with the Claude Code extension
#   claude-desktop  Claude Desktop from Anthropic's apt repository, updated by unattended-upgrades
#   libreoffice     LibreOffice Writer, Calc and Impress .debs from the distribution, with the language pack for
#                   your locale and, on GNOME, its GNOME integration and GNOME's Document Scanner; the dock gets
#                   the Start Center with the toolbox's icon in place of Writer
#   software        GNOME Software, the app store, with its plugins for apt packages and Flatpak, and Flathub;
#                   on Ubuntu, unattended-upgrades also installs Ubuntu's bug-fix updates (-updates)
#   budslink        BudsLink, a Flatpak from Flathub for every user: battery levels and noise control for
#                   Bluetooth earbuds; adds Flatpak and Flathub where they are missing
#   gnome           Dash to Dock and AppIndicator from extensions.gnome.org, Extension Manager, and the GNOME
#                   session in place of the Ubuntu session and Ubuntu's extensions
#   extensions      Bluetooth Battery Meter, Media Controls and Vitals (left off) from extensions.gnome.org, and
#                   Dock Genie from its GitHub releases, with the settings of every extension the toolbox installs
#   look           Adwaita in every app (following light/dark), Yaru icons, the Ubuntu logo on the dock's
#                   Show Apps button, orange accent, Ubuntu wallpaper, minimize/maximize buttons, and Firefox,
#                   Claude and VS Code pinned to the dock
#   updaters        Remove Ubuntu's Software Updater, its notices and its release-upgrade window, where
#                   GNOME Software shows the updates
#   debloat         Remove telemetry, crash reporters, server and VM packages, the Help app, and Chinese
#                   input methods where they are not in use
#   --status        print one "step<TAB>state" line per step; changes nothing
#   --sources       only add the keys, apt repositories and apt settings of the given steps, without updating
#                   apt's lists or installing anything: install.sh adds every repository first, then updates once
#   --snap-profile  only copy Firefox's Snap profile to ~/.mozilla/firefox, before the Ubuntu cleanup deletes it
# Runs as your regular user, since GNOME settings belong to the user; it uses sudo for system changes.
set -euo pipefail

# install.sh puts lib.sh in front of this script. On its own, the script reads the copy beside it (the two
# downloaded together) or else the checkout's common/lib.sh.
# shellcheck source=common/lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	. "$(dirname -- "${BASH_SOURCE[0]:-/}")/../common/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }
require_user

all_steps=(upgrade firefox vscode claude-desktop libreoffice software budslink gnome extensions look updaters debloat)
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
[[ $pkg_manager == apt ]] || fail "The desktop setup needs apt (Debian, Ubuntu and their derivatives)."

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
yaru_packages=(yaru-theme-gtk yaru-theme-sound)
gnome_extensions=(dash-to-dock@micxgx.gmail.com appindicatorsupport@rgcjonas.gmail.com)
# The extensions step's own. Dock Genie is not on extensions.gnome.org; it comes from its GitHub releases.
dock_genie=dock-genie@mordillosan.github.io
dock_genie_repo=https://github.com/mordilloSan/dock-genie
more_extensions=(Bluetooth-Battery-Meter@maniacx.github.com media-controller@naimur Vitals@CoreCoding.com "$dock_genie")
# Installed but not turned on: switch it on in Extension Manager when you want it.
off_extensions=(Vitals@CoreCoding.com)
# The settings of the extensions from both steps, as dconf dump /org/gnome/shell/extensions/ prints them; other
# settings keep their defaults. Left out: what belongs to one machine (Bluetooth Battery Meter's paired devices,
# the monitor Dash to Dock prefers) and what is a record rather than a choice (the version Media Controls last
# announced). Dock Genie keeps its defaults. Ubuntu Dock reads the dash-to-dock settings too.
extension_settings=$(
	cat <<'EOF'
[dash-to-dock]
apply-custom-theme=true
autohide-in-fullscreen=false
background-color='rgb(61,56,70)'
background-opacity=0.70999999999999996
click-action='focus-minimize-or-previews'
custom-background-color=false
custom-theme-shrink=false
customize-alphas=true
dash-max-icon-size=48
disable-overview-on-startup=true
dock-fixed=false
dock-position='BOTTOM'
height-fraction=0.90000000000000002
icon-size-fixed=false
intellihide=false
intellihide-mode='ALL_WINDOWS'
isolate-workspaces=true
max-alpha=0.90000000000000002
min-alpha=0.5
multi-monitor=true
running-indicator-style='DEFAULT'
transparency-mode='DYNAMIC'

[appindicator]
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

[media-controller]
card-art-backdrop=true
card-art-size='medium'
controls-on-left=false
lyrics-online-lookup=true
show-loop=true
show-seek-backward=false
show-shuffle=true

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
theme_service=$HOME/.config/systemd/user/gtk3-theme-auto.service
# Dash to Dock asks the icon theme for view-app-grid-<session mode>-symbolic on its Show Apps button, and shows
# the plain grid when there is none: Yaru has the Ubuntu logo under the Ubuntu session's name only. The look step
# links Yaru's logo in colour under the GNOME session's name ("user") in your own hicolor folder, which every
# icon theme falls back to. A PNG keeps its colours: the Shell repaints only the files named -symbolic.svg.
yaru_icons=/usr/share/icons/Yaru
user_icons=$HOME/.local/share/icons/hicolor
show_apps_icon=view-app-grid-user-symbolic
# The dock gets one launcher for the whole suite, the Start Center, in place of the Writer that Ubuntu pins. Yaru
# draws its own icon under the launcher's icon name and a theme's icon wins over your hicolor folder, so the
# toolbox's icon goes there under a name of its own, with a copy of the launcher in your applications folder
# that asks for it. The icon is desktop/libreoffice-startcenter-custom.svg, kept here too since this script
# also runs with no file beside it.
system_apps=/usr/share/applications
user_apps=$HOME/.local/share/applications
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
# Lets unattended-upgrades install Ubuntu's bug-fix updates (the -updates pocket), not only its security fixes.
ubuntu_updates_conf=/etc/apt/apt.conf.d/51unattended-upgrades-ubuntu-updates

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

# Purging a package that Ubuntu's desktop metapackage depends on removes the metapackage too, and a later
# apt autoremove would then remove the whole desktop. Mark what it installed as installed by hand first.
keep_desktop_packages() {
	local meta deps
	for meta in ubuntu-desktop ubuntu-desktop-minimal; do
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
# to read its sources at all.
kept_source() {
	grep -qsE --exclude="$1" "^[^#]*$2" /etc/apt/sources.list /etc/apt/sources.list.d/*.list \
		/etc/apt/sources.list.d/*.sources || return 1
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

# Have unattended-upgrades update packages from this origin in the background, as it does for the distribution.
auto_update() {
	write_root_file "/etc/apt/apt.conf.d/51unattended-upgrades-$1" "Unattended-Upgrade::Origins-Pattern {
  \"$2\";
};"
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

extension_dir() {
	echo "$HOME/.local/share/gnome-shell/extensions/$1"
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

# Dock Genie is not on extensions.gnome.org, so Extension Manager does not update it: each run installs its latest
# GitHub release when that is not the version installed. Sets the caller's installed=1 when it installed one.
install_dock_genie() {
	local metadata tag current=
	metadata=$(extension_dir "$dock_genie")/metadata.json
	[[ ! -f $metadata ]] || current=$(sed -n 's/.*"version-name": *"\([^"]*\)".*/\1/p' "$metadata")
	# GitHub sends releases/latest on to the latest release's page, whose path ends with its tag (v0.4.0).
	if ! tag=$(fetch_url -o /dev/null -w '%{url_effective}' "$dock_genie_repo/releases/latest"); then
		[[ -n $current ]] || fail "Could not reach $dock_genie_repo to download Dock Genie."
		notice "Could not reach GitHub; kept Dock Genie $current"
		return 0
	fi
	tag=${tag##*/}
	if [[ -n $current && ${tag#v} == "$current" ]]; then
		return 0
	fi
	info "Installing Dock Genie ${tag#v}..."
	fetch_url -o "$tmp_dir/extension.zip" "$dock_genie_repo/releases/download/$tag/$dock_genie.shell-extension.zip"
	gnome-extensions install --force "$tmp_dir/extension.zip"
	ok "Dock Genie ${tag#v} installed"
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

# Succeeds when dconf holds every one of extension_settings.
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

# Flathub is a system-wide Flatpak remote. Not a pipe: grep -q stops reading early, which pipefail would count.
have_flathub() {
	grep -qx flathub < <(flatpak remotes --system --columns=name 2>/dev/null)
}

state_software() {
	local version
	version=$(deb_version gnome-software)
	if [[ $version == 'not installed' ]]; then
		echo "$version"
	elif ! pkg_installed gnome-software-plugin-flatpak; then
		echo "$version, no Flatpak plugin"
	elif ! have_flathub; then
		echo "$version, no Flathub"
	elif [[ $distro == ubuntu && ! -e $ubuntu_updates_conf ]]; then
		echo "$version, Ubuntu bug fixes not automatic"
	else
		echo "$version"
	fi
}

# The version of a Flatpak app, installed for the system or for this user, as its maker names it: "0.2.2".
# awk reads every line: stopping at the first match would end flatpak early, which pipefail would count.
flatpak_version() {
	flatpak list --app --columns=application,version 2>/dev/null |
		awk -F'\t' -v app="$1" '!found && $1 == app {print ($2 == "" ? "installed" : $2); found = 1} END {exit !found}'
}

state_budslink() {
	flatpak_version "$budslink" || echo 'not installed'
}

state_gnome() {
	local extension
	have_gnome || {
		echo 'GNOME not found'
		return
	}
	if pkg_installed ubuntu-session || pkg_installed gnome-shell-ubuntu-extensions; then
		echo 'Ubuntu session'
		return
	fi
	for extension in "${gnome_extensions[@]}"; do
		[[ -d $HOME/.local/share/gnome-shell/extensions/$extension ]] || {
			echo 'extensions missing'
			return
		}
	done
	echo upstream
}

state_extensions() {
	local extension absent=0
	have_gnome || {
		echo 'GNOME not found'
		return
	}
	for extension in "${more_extensions[@]}"; do
		[[ -d $(extension_dir "$extension") ]] || ((++absent))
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
	# gtk3-tema-auto is the same service, as pos-instalacao.sh named it; the look step renames it.
	if [[ -e $theme_service || -e ${theme_service%/*}/gtk3-tema-auto.service ]] &&
		[[ $(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null) == "'Adwaita"* ]]; then
		echo applied
	else
		echo 'not applied'
	fi
}

# How many of the given packages are installed. One dpkg-query for all of them; it prints nothing for those it
# has never heard of.
count_installed() {
	dpkg-query -W -f='${Status}\n' "$@" 2>/dev/null | grep -cx 'install ok installed' || true
}

state_updaters() {
	local count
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

state_debloat() {
	local count packages=("${telemetry_packages[@]}" "${unused_apps[@]}" spice-vdagent)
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
		"state_${step//-/_}" >"$status_dir/$step" 2>/dev/null </dev/null &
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
	auto_update mozilla site=packages.mozilla.org
}

# The same as Mozilla's script on linux.firefox.com, plus background updates and a copy of the Snap profile.
step_firefox() {
	local changed=0 pack
	copy_snap_profile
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
	pack=$(language_pack firefox-l10n)
	[[ -z $pack ]] || apt_install "$pack"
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
	auto_update vscode 'origin=code stable'
}

step_vscode() {
	local changed=0
	sources_vscode
	if ((changed)) || ! pkg_installed code; then
		refresh_lists
	fi
	apt_install code
	ok "VS Code $(deb_version code) from Microsoft"
	# VS Code updates its extensions itself, so one already there is left as it is. The AI setup applies to the
	# Claude Code inside it.
	if [[ " $(code --list-extensions 2>/dev/null | tr '\n' ' ') " == *" $claude_extension "* ]]; then
		ok "Claude Code extension already installed"
	else
		info "Installing the Claude Code extension..."
		code --install-extension "$claude_extension" >/dev/null
		ok "Claude Code extension installed"
	fi
}

sources_claude_desktop() {
	local key=/usr/share/keyrings/claude-desktop-archive-keyring.asc
	if ! kept_source claude-desktop.list 'downloads\.claude\.ai/claude-desktop/apt' 'Claude Desktop'; then
		# No fingerprint to pin: the key is trusted as served over HTTPS from downloads.claude.ai.
		install_key https://downloads.claude.ai/claude-desktop/key.asc "$key"
		write_root_file /etc/apt/sources.list.d/claude-desktop.list \
			"deb [arch=amd64,arm64 signed-by=$key] https://downloads.claude.ai/claude-desktop/apt/stable stable main"
	fi
	auto_update claude-desktop site=downloads.claude.ai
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

# LibreOffice's word processor, spreadsheet and slides from the distribution, which updates them with the rest
# of the system. libreoffice-gnome draws them with GTK and opens files from GNOME's network places.
# On GNOME the dock gets the Start Center with the toolbox's icon, and Writer leaves it; GNOME's Document
# Scanner (simple-scan) comes along, to scan pages into a PDF.
step_libreoffice() {
	local packages=("${libreoffice_apps[@]/#/libreoffice-}") pack
	! have_gnome || packages+=(libreoffice-gnome simple-scan)
	pack=$(language_pack libreoffice-l10n)
	[[ -z $pack ]] || packages+=("$pack")
	apt_install "${packages[@]}"
	ok "LibreOffice $(deb_version libreoffice-core): Writer, Calc and Impress"
	! pkg_installed simple-scan || ok "Document Scanner $(deb_version simple-scan)"

	have_gnome && [[ -f $system_apps/$startcenter.desktop ]] || return 0
	mkdir -p "$user_icons/scalable/apps" "$user_apps"
	printf '%s\n' "$startcenter_icon" >"$user_icons/scalable/apps/$startcenter-custom.svg"
	# Only the launcher's own icon: its actions (Writer, Calc and the rest) name none.
	sed "/^\[Desktop Entry\]/,/^\[Desktop Action/ s/^Icon=.*/Icon=$startcenter-custom/" \
		"$system_apps/$startcenter.desktop" >"$user_apps/$startcenter.desktop"
	unpin_from_dock libreoffice-writer.desktop
	pin_to_dock "$startcenter.desktop"
}

# Flatpak from the distribution, with Flathub as a system-wide remote: its apps are there for every user.
add_flathub() {
	command -v flatpak >/dev/null || apt_install flatpak
	have_flathub && return 0
	info "Adding Flathub..."
	sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
	ok "Flathub added"
}

# GNOME Software from the distribution: on Ubuntu it takes the place of the App Center, a Snap that the Ubuntu
# cleanup removes. Its Recommends bring the plugin that lists and updates apt packages; the Flatpak plugin adds
# Flatpak apps, from Flathub, set up for every user.
step_software() {
	local changed=0
	apt_install gnome-software gnome-software-plugin-flatpak
	add_flathub
	# GNOME Software installs apt updates only on "Restart & Update", so unattended-upgrades installs Ubuntu's
	# bug-fix updates (-updates) in the background as well as its security fixes. Debian's default settings already
	# take its point releases. unattended-upgrades fills in ${distro_codename} itself, so it follows a release
	# upgrade.
	# Temporary: remove this once our own app store installs .deb updates in the background without a restart.
	if [[ $distro == ubuntu ]]; then
		# shellcheck disable=SC2016 # the literal ${distro_codename}, for unattended-upgrades
		auto_update ubuntu-updates 'origin=Ubuntu,archive=${distro_codename}-updates'
		ok "Ubuntu's bug-fix updates install in the background"
	fi
	ok "GNOME Software $(deb_version gnome-software) with Flatpak and Flathub"
}

# BudsLink shows the battery of Bluetooth earbuds and their case, and sets their noise control. It is a Flatpak
# from Flathub, by the maker of the Bluetooth Battery Meter extension, installed for every user; GNOME Software
# updates it with the other Flatpak apps. A copy already installed, for the system or for this user, stays.
step_budslink() {
	add_flathub
	if ! flatpak_version "$budslink" >/dev/null; then
		info "Installing BudsLink from Flathub..."
		sudo flatpak install --system --noninteractive flathub "$budslink"
	fi
	ok "BudsLink $(flatpak_version "$budslink")"
}

# Ubuntu's additions to GNOME Shell give way to GNOME's own: Dash to Dock and AppIndicator from
# extensions.gnome.org (updated by Extension Manager) replace the Ubuntu Dock and Ubuntu AppIndicators, and
# the GNOME session replaces the Ubuntu session. gnome-shell-ubuntu-extensions cannot go alone: the Ubuntu
# session and the ubuntu-desktop metapackages depend on it, so they go with it.
step_gnome() {
	local extension installed=0
	have_gnome || {
		notice "GNOME Shell not found; nothing to change"
		return 0
	}
	# Without the GNOME session, removing the Ubuntu one would leave none to log in to.
	apt_install gnome-session
	if pkg_available gnome-shell-extension-manager; then
		apt_install gnome-shell-extension-manager
	else
		notice "Extension Manager is not packaged here; extensions update from extensions.gnome.org instead"
	fi

	for extension in "${gnome_extensions[@]}"; do
		install_extension "$extension"
	done
	enable_extensions "${gnome_extensions[@]}"

	if gdbus call --system --dest org.freedesktop.Accounts \
		--object-path "/org/freedesktop/Accounts/User$(id -u)" \
		--method org.freedesktop.Accounts.User.SetSession gnome >/dev/null 2>&1; then
		ok "GNOME is the session you log in to"
	else
		notice "Could not choose the session: on the login screen, pick GNOME from the gear button."
	fi

	# apt takes the ubuntu-desktop metapackages with them; purge_and_block keeps what those installed.
	purge_and_block linux-toolbox-no-ubuntu-shell.pref gnome-shell-ubuntu-extensions ubuntu-session
	ok "Upstream GNOME Shell set up"
	notice "Log out and back in to use the GNOME session."
}

# More extensions, and the settings of these and of the gnome step's. Their settings apply on top of the gnome
# step's or of Ubuntu's own dock, whichever is there. Vitals is installed but left as it is, off unless you
# turned it on.
step_extensions() {
	local extension enable=() installed=0
	have_gnome || {
		notice "GNOME Shell not found; nothing to change"
		return 0
	}
	command -v dconf >/dev/null || apt_install dconf-cli
	for extension in "${more_extensions[@]}"; do
		if [[ $extension == "$dock_genie" ]]; then
			install_dock_genie
		else
			install_extension "$extension"
		fi
		[[ " ${off_extensions[*]} " == *" $extension "* ]] || enable+=("$extension")
	done
	enable_extensions "${enable[@]}"
	dconf load /org/gnome/shell/extensions/ <<<"$extension_settings"
	ok "Extension settings applied"
	((! installed)) || notice "Log out and back in to start the extensions just installed."
}

step_look() {
	local css=$HOME/.config/gtk-4.0/gtk.css css_text light dark size logo
	have_gnome || {
		notice "GNOME Shell not found; nothing to change"
		return 0
	}
	# Log in to the desktop, not the overview: the Ubuntu Dock does so, upstream Dash to Dock does not by default.
	! command -v dconf >/dev/null || dconf write /org/gnome/shell/extensions/dash-to-dock/disable-overview-on-startup true

	# Ubuntu's wallpaper, for light and dark style and the lock screen.
	! pkg_available ubuntu-wallpapers || apt_install ubuntu-wallpapers
	light=/usr/share/backgrounds/warty-final-ubuntu.png dark=/usr/share/backgrounds/ubuntu-wallpaper-d.png
	if [[ -f $light && -f $dark ]]; then
		gsettings set org.gnome.desktop.background picture-uri "file://$light"
		gsettings set org.gnome.desktop.background picture-uri-dark "file://$dark"
		gsettings set org.gnome.desktop.screensaver picture-uri "file://$dark"
		ok "Ubuntu wallpaper set"
	fi

	# Minimize, maximize and close (upstream GNOME shows close only), set close together in GTK 4 apps as Yaru does.
	gsettings set org.gnome.desktop.wm.preferences button-layout 'appmenu:minimize,maximize,close'
	css_text='/* linux-toolbox: window buttons set close together, as in Ubuntu'"'"'s Yaru */
windowcontrols {
  border-spacing: 0;
}
windowcontrols > button {
  margin: 0 1px;
}'
	if [[ ! -e $css || $(<"$css") == "$css_text" ]] || confirm "$css has other content. Replace it (backup in $css.bak)?"; then
		[[ ! -e $css || $(<"$css") == "$css_text" ]] || backup_file "$css"
		mkdir -p "${css%/*}"
		printf '%s\n' "$css_text" >"$css"
		ok "Minimize, maximize and close buttons"
	else
		notice "Kept $css"
	fi

	# GTK 3 apps do not follow GNOME's light/dark style by themselves (Ubuntu's own settings switched Yaru
	# and Yaru-dark). This user service switches Adwaita and Adwaita-dark whenever the style changes.
	mkdir -p "$HOME/.local/bin" "${theme_service%/*}"
	cat >"$HOME/.local/bin/gtk3-theme-auto" <<'EOF'
#!/bin/sh
# GTK 3 apps follow GNOME's light/dark style (written by linux-toolbox).
apply() {
	case "$(gsettings get org.gnome.desktop.interface color-scheme)" in
	"'prefer-dark'") theme=Adwaita-dark ;;
	*) theme=Adwaita ;;
	esac
	[ "$(gsettings get org.gnome.desktop.interface gtk-theme)" = "'$theme'" ] ||
		gsettings set org.gnome.desktop.interface gtk-theme "$theme"
}
apply
gsettings monitor org.gnome.desktop.interface color-scheme | while read -r _; do apply; done
EOF
	chmod 755 "$HOME/.local/bin/gtk3-theme-auto"
	cat >"$theme_service" <<'EOF'
[Unit]
Description=GTK 3 apps follow GNOME's light/dark style
PartOf=graphical-session.target
After=graphical-session.target

[Service]
ExecStart=%h/.local/bin/gtk3-theme-auto
Restart=on-failure

[Install]
WantedBy=graphical-session.target
EOF
	# pos-instalacao.sh, which this step comes from, named the same service gtk3-tema-auto.
	if [[ -e ${theme_service%/*}/gtk3-tema-auto.service ]]; then
		systemctl --user disable --now gtk3-tema-auto.service >/dev/null 2>&1 || true
		rm -f -- "${theme_service%/*}/gtk3-tema-auto.service" "$HOME/.local/bin/gtk3-tema-auto"
	fi
	if systemctl --user daemon-reload 2>/dev/null; then
		systemctl --user enable gtk3-theme-auto.service 2>/dev/null
		# Restart, so the theme that matches the current style applies now.
		systemctl --user restart gtk3-theme-auto.service
	else
		notice "No user session bus; the theme service starts at your next login"
	fi

	# Yaru icons and Ubuntu's orange accent stay; Yaru's GTK theme and sounds go.
	if pkg_available yaru-theme-icon; then
		apt_install yaru-theme-icon
		sudo apt-mark manual yaru-theme-icon >/dev/null
		gnome_set org.gnome.desktop.interface icon-theme Yaru-dark
		# Links, so the icon follows Yaru's updates. Yaru names its folders for sharp screens 48x48@2x, and
		# hicolor names them 48x48@2.
		for size in 48x48 48x48@2 256x256 256x256@2; do
			logo=$yaru_icons/${size/@2/@2x}/places/start-here.png
			[[ -f $logo ]] || continue
			mkdir -p "$user_icons/$size/actions"
			ln -sfn "$logo" "$user_icons/$size/actions/$show_apps_icon.png"
		done
		# The link to Yaru's one-colour logo that this step made before; the Shell could pick it instead.
		if [[ -L $user_icons/scalable/actions/$show_apps_icon.svg ]]; then
			rm -f -- "$user_icons/scalable/actions/$show_apps_icon.svg"
		fi
	fi
	gnome_set org.gnome.desktop.interface accent-color orange
	gnome_set org.gnome.desktop.sound theme-name freedesktop
	# Yaru's shell theme styles the Ubuntu session: it goes only once that session is gone.
	if pkg_installed ubuntu-session; then
		purge_and_block linux-toolbox-no-yaru.pref "${yaru_packages[@]}"
	else
		purge_and_block linux-toolbox-no-yaru.pref "${yaru_packages[@]}" yaru-theme-gnome-shell
	fi
	ok "Adwaita following light/dark, Yaru icons, orange accent"

	pin_to_dock firefox.desktop
	pin_to_dock com.anthropic.Claude.desktop
	pin_to_dock com.microsoft.VSCode.desktop code.desktop
}

# Ubuntu's own updaters give way to GNOME Software. Without it they are the only window that shows updates, so
# they stay.
step_updaters() {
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
	# On a virtual machine the SPICE agent shares the clipboard and resizes the screen.
	if [[ $(systemd-detect-virt --vm 2>/dev/null || true) == none ]]; then
		packages+=(spice-vdagent)
	fi
	# Only where cloud-init found no datasource, as with the Ubuntu cleanup: elsewhere it provisions the machine.
	if command -v cloud-id >/dev/null && [[ $(cloud-id 2>/dev/null) == none ]]; then
		packages+=(cloud-init cloud-init-base)
	fi
	purge_and_block linux-toolbox-no-telemetry.pref "${packages[@]}"
	# Left behind by dpkg: the installer's cloud-init settings, old logs and crash reports.
	if ! pkg_installed cloud-init; then
		sudo rm -rf /etc/cloud /var/lib/cloud /var/log/cloud-init.log /var/log/cloud-init-output.log
	fi
	sudo rm -rf /var/lib/apport /var/crash

	purge_and_block linux-toolbox-no-unused-apps.pref "${unused_apps[@]}"
	unpin_from_dock org.gnome.Yelp.desktop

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
trap 'rm -rf "$tmp_dir"' EXIT
if [[ $mode == snap-profile ]]; then
	copy_snap_profile
	exit 0
fi
# Every repository first, so that the first update of apt's lists reads them all.
changed=0
for step; do
	! declare -F "sources_${step//-/_}" >/dev/null || "sources_${step//-/_}"
done
[[ $mode != sources ]] || exit 0
for step; do
	"step_${step//-/_}"
done
