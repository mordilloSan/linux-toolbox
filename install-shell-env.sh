#!/usr/bin/env bash
# Write the toolbox's bash settings to one file, ~/.config/linux-toolbox/bashrc, and read it from ~/.bashrc: the
# installed tools on PATH, nvm on first use, history and the Starship prompt.
# Usage: install-shell-env.sh ENV_TEXT, where ENV_TEXT is the content of shell-env.sh.
set -euo pipefail

if [[ $EUID -eq 0 ]]; then
	echo "Run as your regular user, not with sudo." >&2
	exit 1
fi

# Ask on the terminal. No terminal or LINUX_TOOLBOX_NONINTERACTIVE=1 answers No.
confirm() {
	local answer
	[[ ${LINUX_TOOLBOX_NONINTERACTIVE:-0} != 1 ]] || return 1
	{ exec 3<>/dev/tty; } 2>/dev/null || return 1
	printf '\n \033[33m[?]\033[0m %s [y/N] ' "$1" >&3
	IFS= read -r answer <&3 || answer=
	exec 3>&-
	[[ $answer == [yY] ]]
}

notice() {
	printf ' \033[90m[\033[33mNOTICE\033[90m]\033[0m %s\n' "$1"
}

ok() {
	printf ' \033[90m[\033[38;5;154m  OK  \033[90m]\033[0m %s\n' "$1"
}

env_text=${1:?Usage: install-shell-env.sh ENV_TEXT}
env_file=$HOME/.config/linux-toolbox/bashrc
# shellcheck disable=SC2016
hook='if [ -r "$HOME/.config/linux-toolbox/bashrc" ]; then . "$HOME/.config/linux-toolbox/bashrc"; fi'

mkdir -p "${env_file%/*}"
# Replace the file whole, so a shell that starts meanwhile never reads half of it.
printf '%s\n' "$env_text" >"$env_file.new"
mv -f "$env_file.new" "$env_file"
# Earlier versions kept the PATH part in env.sh; without it, the line that read it from ~/.bashrc does nothing.
rm -f "${env_file%/*}/env.sh"

rc=$HOME/.bashrc
added=
if ! grep -Fqxs -- "$hook" "$rc"; then
	printf '\n# linux-toolbox: tools, history and prompt; your own settings go below it\n%s\n' "$hook" >>"$rc"
	added=1
fi

# nvm's installer makes the shell load nvm in full at every start, which delays each new terminal by a
# noticeable fraction of a second; the toolbox's file loads it only when nvm is typed. These are the lines it writes.
# shellcheck disable=SC2016
nvm_lines=(
	'export NVM_DIR="$HOME/.nvm"'
	'[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm'
	'[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion'
)
if grep -Fqxs -- "${nvm_lines[1]}" "$rc"; then
	if confirm "$rc loads nvm at every start, which slows each new terminal. Remove those lines? Without them nvm loads when you first type it."; then
		# Write back into the same file, so its permissions and a link to it stay as they are.
		filtered=$(grep -Fxv -e "${nvm_lines[0]}" -e "${nvm_lines[1]}" -e "${nvm_lines[2]}" -- "$rc" || true)
		printf '%s\n' "$filtered" >"$rc"
		ok "Removed nvm's start-up lines from $rc"
	else
		notice "Kept nvm's start-up lines in $rc"
	fi
fi

ok "bash reads $env_file"
[[ -z $added ]] || notice "Open a new terminal to use the new settings."
