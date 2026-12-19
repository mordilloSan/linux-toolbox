#!/usr/bin/env bash
# What the toolbox's scripts share: the colours, the status lines, the question and the checks.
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
