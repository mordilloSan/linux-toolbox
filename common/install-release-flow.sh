#!/usr/bin/env bash
# Install gh-release-flow and user-wide Make targets.
set -euo pipefail

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=common/lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }
require_user
require_commands gh make

# install --force reports an upgrade of an installed extension without moving its checkout, so upgrade it instead.
if [[ $(gh extension list 2>/dev/null) == *mordilloSan/gh-release-flow* ]]; then
	extension_command=(upgrade release-flow)
else
	extension_command=(install mordilloSan/gh-release-flow)
fi
if ! extension_output=$(gh extension "${extension_command[@]}" 2>&1); then
	printf '%s\n' "$extension_output" >&2
	exit 1
fi

# make splits MAKEFILES at spaces, so it can never load the targets from such a home.
[[ $HOME != *' '* ]] || {
	notice "make cannot load files from a path with spaces; skipped the Make targets. Use gh release-flow directly."
	exit 0
}

# gh release-flow setup-make owns the Make targets and the make shell function; make rf-upgrade refreshes them.
make_config="$HOME/.config/make/release-flow.mk"
replace_answer=
if [[ -e $make_config && $(head -n 1 "$make_config") != '# Written by gh release-flow setup-make'* ]]; then
	# The targets this script wrote up to v1.14.0 are replaced without asking.
	old_targets=$(printf '%s\n' '.PHONY: start-dev open-pr merge-release' '' \
		'start-dev open-pr merge-release:' $'\t@gh release-flow "$@"')
	current_targets=$(printf '%s\n' \
		'.PHONY: start-dev open-pr merge-release rf-version rf-upgrade' \
		'' \
		'start-dev open-pr merge-release:' \
		$'\t@gh release-flow "$@"' \
		'' \
		'rf-version rf-upgrade:' \
		$'\t@gh release-flow "$(@:rf-%=%)"' \
		'' \
		'# Keep project Makefiles that read MAKEFILE_LIST unaware of this file.' \
		'MAKEFILE_LIST :=')
	if [[ $(<"$make_config") != "$old_targets" && $(<"$make_config") != "$current_targets" ]]; then
		if ! confirm "$make_config has different content. Replace it with the release-flow targets?"; then
			notice "Kept the existing $make_config; skipped the Make targets."
			exit 0
		fi
		backup_file "$make_config"
	fi
	replace_answer=y
fi

# setup-make asks before it replaces a file it did not write. The answer is fed to it, because stdin
# may be the piped installer script.
if ! setup_output=$(gh release-flow setup-make <<<"$replace_answer" 2>&1); then
	printf '%s\n' "$setup_output" >&2
	exit 1
fi
[[ $setup_output != *'Open a new terminal'* ]] ||
	notice "Open a new terminal before using the Make targets."
