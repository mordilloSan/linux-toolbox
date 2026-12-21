#!/usr/bin/env bash
# Write the toolbox's bash settings to one file, ~/.config/linux-toolbox/bashrc, and read it from ~/.bashrc: the
# installed tools on PATH, nvm on first use, history and the Starship prompt. An image's part writes it for every
# user: /etc/linux-toolbox/bashrc, read from /etc/bash.bashrc, which bash reads before your ~/.bashrc.
# Usage: install-shell-env.sh ENV_TEXT, where ENV_TEXT is the content of shell-env.sh.
set -euo pipefail

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=common/lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }
require_user

env_text=${1:?Usage: install-shell-env.sh ENV_TEXT}
env_file=$HOME/.config/linux-toolbox/bashrc
rc=$HOME/.bashrc
# shellcheck disable=SC2016
hook='if [ -r "$HOME/.config/linux-toolbox/bashrc" ]; then . "$HOME/.config/linux-toolbox/bashrc"; fi'
if image_part; then
	env_file=$image_root/etc/linux-toolbox/bashrc
	rc=$image_root/etc/bash.bashrc
	hook='if [ -r /etc/linux-toolbox/bashrc ]; then . /etc/linux-toolbox/bashrc; fi'
fi

mkdir -p "${env_file%/*}"
# Replace the file whole, so a shell that starts meanwhile never reads half of it.
printf '%s\n' "$env_text" >"$env_file.new"
mv -f "$env_file.new" "$env_file"
# Earlier versions kept the PATH part in env.sh; without it, the line that read it from ~/.bashrc does nothing.
rm -f "${env_file%/*}/env.sh"

added=
if ! grep -Fqxs -- "$hook" "$rc"; then
	note='your own settings go below it'
	! image_part || note='for every user, whose own settings in ~/.bashrc win'
	printf '\n# linux-toolbox: tools, history and prompt; %s\n%s\n' "$note" "$hook" >>"$rc"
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
		backup_file "$rc"
		printf '%s\n' "$filtered" >"$rc"
		ok "Removed nvm's start-up lines from $rc"
	else
		notice "Kept nvm's start-up lines in $rc"
	fi
fi

ok "bash reads $env_file"
[[ -z $added ]] || notice "Open a new terminal to use the new settings."
