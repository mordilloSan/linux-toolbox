#!/usr/bin/env bash
# What the toolbox's scripts share: the colours, the status lines, the question, the checks and a few lookups.
# install.sh puts this file in front of each script it runs. A script started on its own reads the copy beside it.

# Not every script uses every colour.
# shellcheck disable=SC2034
readonly RESET=$'\033[0m' GREEN=$'\033[38;5;154m' GREY=$'\033[90m' RED=$'\033[91m' YELLOW=$'\033[33m' BOLD=$'\033[1m'

info() {
	printf ' %s[%s INFO %s]%s %s\n' "$GREY" "$BOLD" "$GREY" "$RESET" "$1"
}

ok() {
	printf ' %s[%s  OK  %s]%s %s\n' "$GREY" "$GREEN" "$GREY" "$RESET" "$1"
}

notice() {
	printf ' %s[%sNOTICE%s]%s %s\n' "$GREY" "$YELLOW" "$GREY" "$RESET" "$1"
}

fail() {
	printf ' %s[%sFAILED%s]%s %s\n' "$GREY" "$RED" "$GREY" "$RESET" "$1" >&2
	exit 1
}

# Stop on a machine the toolbox has nothing for, and say where to ask for it.
unsupported() {
	fail "$1"$'\n'"          To ask for it, open an issue at https://github.com/mordilloSan/linux-toolbox/issues"
}

# Open the terminal as fd 3, to ask on it. Fails with no terminal or with LINUX_TOOLBOX_NONINTERACTIVE=1.
open_terminal() {
	[[ ${LINUX_TOOLBOX_NONINTERACTIVE:-0} != 1 ]] && { exec 3<>/dev/tty; } 2>/dev/null
}

# Ask on the terminal. No terminal or LINUX_TOOLBOX_NONINTERACTIVE=1 answers No.
confirm() {
	local answer
	open_terminal || return 1
	printf '\n %s[?]%s %s [y/N] ' "$YELLOW" "$RESET" "$1" >&3
	IFS= read -r answer <&3 || answer=
	exec 3>&-
	[[ $answer == [yY] ]]
}

# Read one key from the terminal on fd 3 into the caller's key: up, down, pgup, pgdn, home, end, enter, or the
# character typed. Any other special key (F5, Shift+Down, Alt+x) reads as "other", whole, so that none of its
# characters counts as typed.
read_key() {
	local char sequence=''
	# Enter reads as an empty key. So does a terminal that has closed, which ends the question.
	IFS= read -rsn1 key <&3 || key=
	case $key in
	'') key=enter ;;
	$'\033')
		# A special key sends Esc and then, at once, the rest: "[" or "O", any digits, and a closing letter or "~".
		while IFS= read -rsn1 -t 0.1 char <&3; do
			sequence+=$char
			[[ $sequence == '[' || $sequence == O || $char != [~A-Za-z] ]] || break
		done
		case $sequence in
		'[A' | OA) key=up ;;
		'[B' | OB) key=down ;;
		'[5~') key=pgup ;;
		'[6~') key=pgdn ;;
		'[H' | OH | '[1~' | '[7~') key=home ;;
		'[F' | OF | '[4~' | '[8~') key=end ;;
		*) key=other ;;
		esac
		;;
	esac
}

# Arrow-key list on the terminal, which the caller opened as fd 3. MODE is "one", where Enter takes the row under
# the cursor, or "many", where Space ticks rows and Enter takes the ticked ones. Works on the caller's menu_rows
# (the text of each row), menu_cursor (the row to start on, and then the row Enter was pressed on) and, for
# "many", menu_picked (1 for each ticked row, 0 for the others). A list longer than the terminal scrolls.
menu() {
	# shellcheck disable=SC2154 # menu_rows is the caller's.
	local mode=$1 title=$2 hint=$3 count=${#menu_rows[@]} top=0 drawn=0 height frame line mark box text key i
	printf '\n %s[?]%s %s\n     %s%s%s\n' "$YELLOW" "$RESET" "$title" "$GREY" "$hint" "$RESET" >&3
	# Hide the terminal cursor while the list redraws; restore it on exit or Ctrl+C.
	printf '\033[?25l' >&3
	trap 'printf "\033[?25h" >&3' EXIT
	while :; do
		# The rows that fit under the title and the hint, measured on every pass in case the window changed size.
		# A terminal that does not know its size says 0, which counts as 24 lines.
		height=$(stty size <&3 2>/dev/null) || height=
		height=${height%% *}
		((height > 0)) || height=24
		height=$((height - 4))
		# A longer list gives two of those lines to the counts of the rows above and below.
		((count <= height)) || height=$((height - 2))
		((height >= 1)) || height=1
		((height <= count)) || height=$count
		# Scroll just far enough to keep the cursor in view.
		((menu_cursor >= top)) || top=$menu_cursor
		((menu_cursor < top + height)) || top=$((menu_cursor - height + 1))
		((top + height <= count)) || top=$((count - height))
		# Build the whole frame first and write it once, so the terminal never shows a half-drawn list. Redraw in
		# place after the first pass, with line wrap off: a wrapped row would make the cursor-up miss.
		frame=''
		((drawn == 0)) || frame=$'\033['${drawn}A
		frame+=$'\033[?7l'
		drawn=$height
		if ((count > height)); then
			drawn=$((height + 2))
			frame+=$'\r\033[K'
			((top == 0)) || frame+="     $GREY↑ $top more$RESET"
			frame+=$'\n'
		fi
		for ((i = top; i < top + height; i++)); do
			mark=' ' box='' text=${menu_rows[i]}
			((i != menu_cursor)) || mark="$GREEN>$RESET" text="$BOLD$text$RESET"
			if [[ $mode == many ]]; then
				box='[ ] '
				((menu_picked[i] == 0)) || box="${GREEN}[x]$RESET "
			fi
			printf -v line '\r\033[K   %s %s%*d) %s\n' "$mark" "$box" "${#count}" $((i + 1)) "$text"
			frame+=$line
		done
		if ((count > height)); then
			frame+=$'\r\033[K'
			((top + height == count)) || frame+="     $GREY↓ $((count - top - height)) more$RESET"
			frame+=$'\n'
		fi
		# Clear what an earlier, taller frame left below.
		frame+=$'\033[J\033[?7h'
		printf '%s' "$frame" >&3
		read_key
		case $key in
		enter) break ;;
		up | k) menu_cursor=$(((menu_cursor + count - 1) % count)) ;;
		down | j) menu_cursor=$(((menu_cursor + 1) % count)) ;;
		pgup) menu_cursor=$((menu_cursor > height ? menu_cursor - height : 0)) ;;
		pgdn) menu_cursor=$((menu_cursor + height < count ? menu_cursor + height : count - 1)) ;;
		home) menu_cursor=0 ;;
		end) menu_cursor=$((count - 1)) ;;
		' ') [[ $mode != many ]] || menu_picked[menu_cursor]=$((! menu_picked[menu_cursor])) ;;
		[0-9])
			# 0 is the tenth row.
			((key)) || key=10
			if ((key <= count)); then
				menu_cursor=$((key - 1))
				[[ $mode != many ]] || menu_picked[menu_cursor]=$((! menu_picked[menu_cursor]))
			fi
			;;
		esac
	done
	printf '\033[?25h' >&3
	trap - EXIT
}

# Which part of the setup this run does, from LINUX_TOOLBOX_PART: all of it (the default), system (packages and
# system files, as root and with no desktop session: what an OS installer can run), user (your settings and
# home folder, as you and without sudo: what a first login can run) or image (the system part, and in place of
# the user part the same settings as the defaults of every user, so that nothing is left for a login to do:
# what an OS installer's image runs).
part=${LINUX_TOOLBOX_PART:-all}
case $part in
all | system | user | image) ;;
*) fail "LINUX_TOOLBOX_PART is $part: it can be all, system, user or image." ;;
esac
system_part() { [[ $part != user ]]; }
user_part() { [[ $part == all || $part == user ]]; }
image_part() { [[ $part == image ]]; }
# The image part writes every user's defaults under /etc, /usr/local and /var/lib itself, so it runs as root.
# LINUX_TOOLBOX_IMAGE_ROOT stands in for /, for the tests.
image_root=${LINUX_TOOLBOX_IMAGE_ROOT:-}
[[ $part != image || -n $image_root ]] || ((EUID == 0)) ||
	fail "LINUX_TOOLBOX_PART=image runs as root, as an OS installer's last step."
# As root the system and image parts need no sudo, which an OS installer's new system may not have yet. The user
# part never uses it: a step that would stops there rather than wait for a password nobody types.
if [[ $part == system || $part == image ]] && ((EUID == 0)); then
	sudo() {
		[[ ${1:-} != -v ]] || return 0
		"$@"
	}
elif [[ $part == user ]]; then
	sudo() {
		fail "The user part of the setup cannot run as root: sudo $*"
	}
fi

# The system and image parts may run as root; the rest of the setup is yours.
require_user() {
	((EUID != 0)) || [[ $part == system || $part == image ]] || fail "Run as your regular user, not with sudo."
}

require_root() {
	((EUID == 0)) || fail "Run as root, with sudo."
}

# The folder for the programs the toolbox downloads: /usr/local/bin, for every user, where dpkg never writes and
# sudo finds them. LINUX_TOOLBOX_BIN_DIR puts them in another folder, which must be yours: no sudo then.
bin_dir=${LINUX_TOOLBOX_BIN_DIR:-/usr/local/bin}

# Install a downloaded program as $bin_dir/$2. Earlier versions of the toolbox put it in ~/.local/bin, which comes
# before /usr/local/bin on PATH: that copy goes, so this one is the one that runs.
install_bin() {
	local old=$HOME/.local/bin/$2
	if [[ -n ${LINUX_TOOLBOX_BIN_DIR:-} ]]; then
		install -Dm755 "$1" "$bin_dir/$2"
	else
		sudo install -Dm755 "$1" "$bin_dir/$2"
	fi
	if [[ $bin_dir != "$HOME/.local/bin" && -e $old ]]; then
		rm -f -- "$old"
		notice "Removed the old copy in $old"
	fi
}

# Succeeds when the toolbox should install $1: it is missing, or the copy on PATH is its own or from a Snap
# (sandboxed away from home files, and the Ubuntu cleanup deletes it). Any other copy is kept, with no second
# one beside it: Ubuntu Desktop comes with jq in /usr/bin, and the distribution updates it.
wanted() {
	local existing
	existing=$(command -v "$1" || true)
	[[ -z $existing || $existing == "$bin_dir/$1" || $existing == "$HOME/.local/bin/$1" || $existing == /snap/* ]] &&
		return 0
	ok "$1 is already installed at $existing"
	return 1
}

# curl for every download, with curl's own arguments: HTTPS only, redirects included, and no more than a minute
# without data. A download saved to a file (-o) is tried again when the transfer fails. One that is printed is
# not: curl would print the part it already had a second time.
# LINUX_TOOLBOX_DOWNLOADS names a folder of downloads made beforehand, each in a file named by the SHA-256 of
# its address: the installer image has one (build-debian-iso.sh). An address that is there is taken from it,
# with no network; any other is downloaded as ever. The checks a script makes on a download stay the same.
fetch_url() {
	local retries=0 argument previous='' url='' output='' saved
	for argument; do
		[[ $argument != -o ]] || retries=3
		[[ $previous != -o ]] || output=$argument
		[[ $argument != https://* ]] || url=$argument
		previous=$argument
	done
	if [[ -n ${LINUX_TOOLBOX_DOWNLOADS:-} && -n $url ]]; then
		saved=$(printf '%s' "$url" | sha256sum)
		saved=$LINUX_TOOLBOX_DOWNLOADS/${saved%% *}
		if [[ -f $saved ]]; then
			if [[ -n $output ]]; then
				cat -- "$saved" >"$output"
			else
				cat -- "$saved"
			fi
			return
		fi
	fi
	curl -fsSL --proto '=https' --tlsv1.2 --retry "$retries" --speed-limit 1 --speed-time 60 "$@"
}

# Update apt's lists. apt-get update ignores DPkg::Lock::Timeout, so wait while another apt refreshes them.
# LINUX_TOOLBOX_APT_DIR stands in for /etc/apt, for the tests.
# The arguments go in front of apt-get: nothing as root, or sudo env LC_ALL=C and what else sudo should pass on.
apt_update() {
	local output tries=0 cdrom_files cdrom='^[[:space:]]*(deb(-src)?[[:space:]]+(\[[^]]*\][[:space:]]+)?cdrom:)'
	local apt_dir=${LINUX_TOOLBOX_APT_DIR:-/etc/apt}
	# The installation disc left as a source fails every update when it is not inserted. The installer switches it
	# off, but a repository editor (GNOME Software's Software Repositories) can switch it back on. An image's part
	# leaves it: inside the installer, the toolbox's own image installs from the disc, and the installer switches
	# the disc off when it is done.
	mapfile -t cdrom_files < <(image_part || grep -lsE "$cdrom" "$apt_dir/sources.list" "$apt_dir"/sources.list.d/*.list || true)
	if ((${#cdrom_files[@]})); then
		"$@" sed -i -E "s/$cdrom/# \\1/" -- "${cdrom_files[@]}"
		notice "Switched off the installation disc as a package source: apt cannot update from it"
	fi
	# LC_ALL=C: the lock check below matches apt's English text.
	until output=$(LC_ALL=C "$@" apt-get update -qq 2>&1 >/dev/null); do
		if [[ $output != *'Could not get lock'* ]] || ((++tries >= 30)); then
			printf '%s\n' "$output" >&2
			fail "Failed to update package lists"
		fi
		sleep 10
	done
	[[ -z $output ]] || printf '%s\n' "$output" >&2
}

# Stop unless every named command is installed.
require_commands() {
	local command
	for command; do
		command -v "$command" >/dev/null || fail "$command is required. Run the complete installer first."
	done
}

# Set the two names that downloads use for this machine's processor, or stop when the toolbox has nothing for
# it: go_arch is amd64 or arm64 (Go's names), machine_arch is x86_64 or aarch64 (what uname -m prints).
require_arch() {
	# shellcheck disable=SC2034
	case $(uname -m) in
	x86_64 | amd64) go_arch=amd64 machine_arch=x86_64 ;;
	aarch64 | arm64) go_arch=arm64 machine_arch=aarch64 ;;
	*) unsupported "Unsupported architecture: $(uname -m). The toolbox supports x86-64 and ARM64." ;;
	esac
}

# Set pkg_manager to apt or dnf when the distribution's family (its ID, then its ID_LIKE) uses one of them and
# its commands are there. Empty otherwise.
select_package_manager() {
	local family=" $1 ${2:-} "
	pkg_manager=
	if command -v apt-get >/dev/null && command -v dpkg >/dev/null &&
		[[ $family == *" debian "* || $family == *" ubuntu "* ]]; then
		pkg_manager=apt
	elif command -v dnf >/dev/null && command -v rpm >/dev/null &&
		[[ $family == *" fedora "* || $family == *" rhel "* ]]; then
		pkg_manager=dnf
	fi
}

# Set distro (the ID in /etc/os-release, such as ubuntu), distro_name (as people write it, such as
# "Ubuntu 26.10") and pkg_manager. LINUX_TOOLBOX_OS_RELEASE names another file to read; the tests use it.
detect_distro() {
	local ID='' ID_LIKE='' PRETTY_NAME='' file=${LINUX_TOOLBOX_OS_RELEASE:-/etc/os-release}
	if [[ -r $file ]]; then
		# shellcheck source=/dev/null
		. "$file"
	elif [[ -f /etc/debian_version ]]; then
		ID=debian
	elif [[ -f /etc/redhat-release ]]; then
		ID=rhel
	fi
	# shellcheck disable=SC2034
	distro=${ID:-unknown}
	distro_name=${PRETTY_NAME:-${ID:-unknown}}
	select_package_manager "${ID:-unknown}" "$ID_LIKE"
}

# Stop unless the toolbox installs packages on this distribution.
require_distro() {
	detect_distro
	[[ -n $pkg_manager ]] ||
		unsupported "Unsupported distribution: $distro_name. The toolbox needs apt (Debian, Ubuntu) or dnf (Fedora, RHEL)."
}

# Keep a file of the user's that a step is about to replace: a copy beside it, NAME.bak, in place of an older
# one. apt, dnf, the login shell and make read no *.bak file in the folders the toolbox writes to.
backup_file() {
	cp -p -- "$1" "$1.bak"
	notice "Kept the previous $1 as $1.bak"
}

# Succeeds when the package is installed. detect_distro comes first: it sets pkg_manager.
pkg_installed() {
	if [[ $pkg_manager == apt ]]; then
		[[ $(dpkg-query -W -f='${Status}' "$1" 2>/dev/null) == 'install ok installed' ]]
	else
		rpm -q "$1" &>/dev/null
	fi
}

# Print the proxy settings, one NAME=value a line, for "sudo env": sudo resets the environment. The folder of
# downloads made beforehand goes with them (fetch_url).
proxy_env() {
	local var
	for var in http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY LINUX_TOOLBOX_DOWNLOADS; do
		[[ -z ${!var:-} ]] || printf '%s\n' "$var=${!var}"
	done
}

# Claude Code also comes inside the VS Code extension and inside Claude Desktop (for its Code tab). Both read the
# same ~/.claude, so the AI setup applies to them as well. Print each bundled copy as "version<TAB>app<TAB>path".
bundled_claude() {
	local path
	for path in "$HOME"/.vscode/extensions/anthropic.claude-code-*/resources/native-binary/claude \
		"$HOME"/.config/Claude/claude-code/*/*/claude; do
		[[ -x $path && $path =~ claude-code[-/]([0-9]+(\.[0-9]+)+) ]] || continue
		case $path in
		*/.vscode/*) printf '%s\tVS Code\t%s\n' "${BASH_REMATCH[1]}" "$path" ;;
		*) printf '%s\tClaude Desktop\t%s\n' "${BASH_REMATCH[1]}" "$path" ;;
		esac
	done
}
