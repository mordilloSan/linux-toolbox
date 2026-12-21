# shellcheck shell=bash
# Written by linux-toolbox to ~/.config/linux-toolbox/bashrc, and replaced on every run: by an installer's image
# to /etc/linux-toolbox/bashrc, for every user. Keep your own settings in ~/.bashrc, after the line that reads
# this file, so they win over these.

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

# The rest only for shells you type in.
case $- in *i*) ;; *) return ;; esac

# History: 50,000 lines in memory and 10,000 on disk, with their times. Each command is saved as it ends, so
# every shell's commands reach the file; a shell that is open reads the others' at its next start.
# shellcheck disable=SC2034
HISTSIZE=50000 HISTFILESIZE=10000 HISTCONTROL=ignoreboth HISTTIMEFORMAT='%F %T '
shopt -s histappend histverify
case "${PROMPT_COMMAND-} ${STARSHIP_PROMPT_COMMAND-}" in
*'history -a'*) ;;
*) PROMPT_COMMAND="history -a${PROMPT_COMMAND:+; $PROMPT_COMMAND}" ;;
esac

# Prompt: Starship once the toolbox's prompt item has set it up, for you or, in an installer's image, for every
# user, with your ~/.config/starship.toml when you have one.
linux_toolbox_starship=$HOME/.config/linux-toolbox/starship.toml
[ -r "$linux_toolbox_starship" ] || linux_toolbox_starship=/etc/linux-toolbox/starship.toml
if command -v starship >/dev/null && [ -r "$linux_toolbox_starship" ]; then
	if [ -z "${STARSHIP_CONFIG-}" ] && [ ! -e "$HOME/.config/starship.toml" ]; then
		export STARSHIP_CONFIG="$linux_toolbox_starship"
	fi
	eval "$(starship init bash)"
fi
unset linux_toolbox_starship
