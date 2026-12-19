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

# Ask on the terminal. No terminal or LINUX_TOOLBOX_NONINTERACTIVE=1 answers No.
confirm() {
	local answer
	[[ ${LINUX_TOOLBOX_NONINTERACTIVE:-0} != 1 ]] || return 1
	{ exec 3<>/dev/tty; } 2>/dev/null || return 1
	printf '\n %s[?]%s %s [y/N] ' "$YELLOW" "$RESET" "$1" >&3
	IFS= read -r answer <&3 || answer=
	exec 3>&-
	[[ $answer == [yY] ]]
}

require_user() {
	((EUID != 0)) || fail "Run as your regular user, not with sudo."
}

require_root() {
	((EUID == 0)) || fail "Run as root, with sudo."
}

# curl for every download, with curl's own arguments: HTTPS only, redirects included, and no more than a minute
# without data. A download saved to a file (-o) is tried again when the transfer fails. One that is printed is
# not: curl would print the part it already had a second time.
fetch_url() {
	local retries=0 argument
	for argument; do
		[[ $argument != -o ]] || retries=3
	done
	curl -fsSL --proto '=https' --tlsv1.2 --retry "$retries" --speed-limit 1 --speed-time 60 "$@"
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
	*) fail "Unsupported architecture: $(uname -m)" ;;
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
		fail "Unsupported distribution: $distro_name. The toolbox needs apt (Debian, Ubuntu) or dnf (Fedora, RHEL)."
}

# Succeeds when the package is installed. detect_distro comes first: it sets pkg_manager.
pkg_installed() {
	if [[ $pkg_manager == apt ]]; then
		[[ $(dpkg-query -W -f='${Status}' "$1" 2>/dev/null) == 'install ok installed' ]]
	else
		rpm -q "$1" &>/dev/null
	fi
}

# Print the proxy settings, one NAME=value a line, for "sudo env": sudo resets the environment.
proxy_env() {
	local var
	for var in http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY; do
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
