#!/usr/bin/env bash
# Give bash and zsh the same tools from one file: ~/.config/linux-toolbox/env.sh, read from ~/.bashrc and ~/.zshenv.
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
env_file=$HOME/.config/linux-toolbox/env.sh
# shellcheck disable=SC2016
hook='if [ -r "$HOME/.config/linux-toolbox/env.sh" ]; then . "$HOME/.config/linux-toolbox/env.sh"; fi'

mkdir -p "${env_file%/*}"
# Replace the file whole, so a shell that starts meanwhile never reads half of it.
printf '%s\n' "$env_text" >"$env_file.new"
mv -f "$env_file.new" "$env_file"

added=
add_hook() {
	grep -Fqxs -- "$hook" "$1" && return
	printf '\n# linux-toolbox: the same tools in bash and zsh\n%s\n' "$hook" >>"$1"
	added=1
}
add_hook "$HOME/.bashrc"
# ~/.zshenv, not ~/.zshrc: zsh reads it for every shell, including the one an editor starts to read PATH.
! command -v zsh >/dev/null || add_hook "${ZDOTDIR:-$HOME}/.zshenv"

# nvm's installer makes the shell load nvm in full at every start, which delays each new terminal by a
# noticeable fraction of a second; env.sh loads it only when nvm is typed. These are the lines it writes.
# shellcheck disable=SC2016
nvm_lines=(
	'export NVM_DIR="$HOME/.nvm"'
	'[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm'
	'[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion'
)
for rc in "$HOME/.bashrc" "${ZDOTDIR:-$HOME}/.zshrc"; do
	grep -Fqxs -- "${nvm_lines[1]}" "$rc" || continue
	if confirm "$rc loads nvm at every start, which slows each new terminal. Remove those lines? Without them nvm loads when you first type it."; then
		# Write back into the same file, so its permissions and a link to it stay as they are.
		filtered=$(grep -Fxv -e "${nvm_lines[0]}" -e "${nvm_lines[1]}" -e "${nvm_lines[2]}" -- "$rc" || true)
		printf '%s\n' "$filtered" >"$rc"
		ok "Removed nvm's start-up lines from $rc"
	else
		notice "Kept nvm's start-up lines in $rc"
	fi
done

ok "bash and zsh read $env_file"
[[ -z $added ]] || notice "Open a new terminal so your shell finds the installed tools."
