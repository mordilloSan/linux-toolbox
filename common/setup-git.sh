#!/usr/bin/env bash
set -euo pipefail

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=common/lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }
require_user

mode=${1:-all}
case $mode in
all | identity | github) ;;
*)
	fail "Usage: $0 [identity|github]"
	;;
esac

require_commands git
[[ $mode == identity ]] || require_commands gh

if [[ $mode != github ]]; then
	name=$(git config --global --get user.name || true)
	email=$(git config --global --get user.email || true)
	# Read the terminal, not stdin: when this script is piped into bash, stdin is the script itself.
	read -r -p "Git name${name:+ [$name]}: " input </dev/tty
	name=${input:-$name}
	read -r -p "Git email${email:+ [$email]}: " input </dev/tty
	email=${input:-$email}
	[[ -n $name ]] || fail 'Enter a Git name.'
	[[ -n $email ]] || fail 'Enter a Git email.'
	git config --global user.name "$name"
	git config --global user.email "$email"
	echo "Git configured for $name <$email>."
fi

if [[ $mode != identity ]]; then
	if [[ -n ${WSL_INTEROP:-} && -z $(gh config get browser 2>/dev/null) ]] &&
		command -v explorer.exe >/dev/null 2>&1; then
		gh config set browser explorer.exe
	fi
	if gh auth status --hostname github.com >/dev/null 2>&1; then
		echo 'GitHub CLI is already authenticated.'
	else
		# gh copies the one-time code to the clipboard by default, and warns where there is no clipboard tool.
		gh auth login --hostname github.com --git-protocol https --web --clipboard=false
	fi
	gh auth setup-git --hostname github.com
	gh auth status --hostname github.com
fi
