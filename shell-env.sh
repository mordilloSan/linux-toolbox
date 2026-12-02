# shellcheck shell=bash
# Written by linux-toolbox to ~/.config/linux-toolbox/env.sh, and replaced on every run: keep your own
# settings in your shell's own files. Bash reads it from ~/.bashrc and zsh from ~/.zshenv, so both shells
# find the same tools. It runs nothing at start, so a new shell opens as fast as without it.

# Put a folder first on PATH, unless it is already there.
linux_toolbox_path() {
	case ":$PATH:" in
	*":$1:"*) ;;
	*) PATH="$1:$PATH" ;;
	esac
}
linux_toolbox_path /usr/local/go/bin
linux_toolbox_gopath=${GOPATH:-$HOME/go}
# Where go install puts programs: GOBIN, else the bin folder of the first GOPATH entry.
linux_toolbox_path "${GOBIN:-${linux_toolbox_gopath%%:*}/bin}"
unset linux_toolbox_gopath
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
# The Node.js that new shells use, through the link that follows nvm's default (see nvm below).
linux_toolbox_path "$NVM_DIR/versions/node/current/bin"
linux_toolbox_path "$HOME/.local/bin"
export PATH
unset -f linux_toolbox_path

# nvm loads when it is typed, not at every start. After a command that can change nvm's default, the link
# above moves to it, so `nvm alias default 24` reaches every shell; `nvm use 24` stays in this one.
linux_toolbox_nvm() {
	nvm() {
		if [ ! -s "$NVM_DIR/nvm.sh" ]; then
			echo "nvm is not installed in $NVM_DIR" >&2
			return 127
		fi
		# Loading nvm replaces this function with its own, which runs the command; this one is put back after.
		# shellcheck source=/dev/null
		. "$NVM_DIR/nvm.sh" --no-use || {
			linux_toolbox_nvm
			return 1
		}
		nvm "$@"
		set -- "$?" "${1-}"
		# Resolving the default takes nvm a fraction of a second, so only after the commands that change it.
		case $2 in
		alias | unalias | install | uninstall) set -- "$1" "$(nvm version default 2>/dev/null)" ;;
		*) set -- "$1" ;;
		esac
		linux_toolbox_nvm
		case ${2-} in
		v*)
			if [ -d "$NVM_DIR/versions/node/$2" ] &&
				[ "$(readlink "$NVM_DIR/versions/node/current")" != "$NVM_DIR/versions/node/$2" ]; then
				ln -sfn "$NVM_DIR/versions/node/$2" "$NVM_DIR/versions/node/current"
			fi
			;;
		esac
		return "$1"
	}
}
linux_toolbox_nvm
