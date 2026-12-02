#!/usr/bin/env bash
# Set up zsh with plugins (antidote: autosuggestions and syntax highlighting), cached completion, a long shared
# history and the Starship prompt; bash gets the same prompt and history. Each shell reads a file in
# ~/.config/linux-toolbox that is replaced on every run, so your own settings stay in ~/.zshrc and ~/.bashrc.
set -euo pipefail

if ((EUID == 0)); then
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

info() {
	printf ' \033[90m[\033[1m INFO \033[90m]\033[0m %s\n' "$1"
}

ok() {
	printf ' \033[90m[\033[38;5;154m  OK  \033[90m]\033[0m %s\n' "$1"
}

notice() {
	printf ' \033[90m[\033[33mNOTICE\033[90m]\033[0m %s\n' "$1"
}

for command in curl git install sha256sum tar zsh; do
	command -v "$command" >/dev/null || {
		echo "$command is required. Run the complete installer first." >&2
		exit 1
	}
done

case $(uname -m) in
x86_64 | amd64) arch=x86_64 ;;
aarch64 | arm64) arch=aarch64 ;;
*)
	echo "Unsupported architecture: $(uname -m)" >&2
	exit 1
	;;
esac

config_dir=$HOME/.config/linux-toolbox
zdotdir=${ZDOTDIR:-$HOME}
install_dir=${LINUX_TOOLBOX_BIN_DIR:-$HOME/.local/bin}
mkdir -p "$HOME/.cache" "$config_dir"
tmp_dir=$(mktemp -d "$HOME/.cache/linux-toolbox.XXXXXX")
trap 'rm -rf "$tmp_dir"' EXIT

# Starship from its latest release, checked against the checksum published beside it. A Snap copy does not
# count, as with the shell tools.
existing=$(command -v starship || true)
if [[ -z $existing || $existing == "$install_dir/starship" || $existing == /snap/* ]] ||
	confirm "starship found at $existing. Also install the latest starship in $install_dir?"; then
	info "Installing or updating Starship..."
	url=https://github.com/starship/starship/releases/latest/download/starship-$arch-unknown-linux-musl.tar.gz
	checksum=$(curl -fsSL --speed-limit 1 --speed-time 60 "$url.sha256")
	checksum=${checksum%%[[:space:]]*}
	[[ $checksum =~ ^[0-9a-f]{64}$ ]] || {
		echo "Could not verify the latest Starship release." >&2
		exit 1
	}
	curl -fsSL --speed-limit 1 --speed-time 60 "$url" -o "$tmp_dir/starship.tar.gz"
	printf '%s  %s\n' "$checksum" "$tmp_dir/starship.tar.gz" | sha256sum --check --quiet
	tar -xzf "$tmp_dir/starship.tar.gz" -C "$tmp_dir" starship
	install -Dm755 "$tmp_dir/starship" "$install_dir/starship"
	ok "Starship installed"
else
	notice "Kept $existing"
fi

antidote_dir=$zdotdir/.antidote
if [[ ! -e $antidote_dir ]]; then
	info "Installing antidote..."
	git clone --quiet --depth 1 https://github.com/mattmc3/antidote.git "$antidote_dir" </dev/null
fi

# A file is rewritten only when its content changes: the plugin list's time tells zsh when to rebuild its bundle.
write_file() {
	[[ ! -f $1 || $(<"$1") != "$2" ]] || return 0
	printf '%s\n' "$2" >"$1.new"
	mv -f "$1.new" "$1"
}

write_file "$config_dir/zsh_plugins.txt" "$(
	cat <<'EOF'
# Written by linux-toolbox, and replaced on every run of its zsh item. Add your own plugins to
# ~/.zsh_plugins.txt; zsh loads both lists. kind:defer loads a plugin just after the first prompt.
zsh-users/zsh-autosuggestions kind:defer
zsh-users/zsh-syntax-highlighting kind:defer
EOF
)"

write_file "$config_dir/starship.toml" "$(
	cat <<'EOF'
# Written by linux-toolbox, and replaced on every run of its zsh item. Starship reads it only when there is
# no ~/.config/starship.toml.

# Show the user name everywhere, not only over SSH.
[username]
show_always = true

[hostname]
disabled = true

# Show the path from home (~/project/src) rather than from the repository's top folder.
[directory]
truncate_to_repo = false
EOF
)"

write_file "$config_dir/zshrc" "$(
	cat <<'EOF'
# Written by linux-toolbox to ~/.config/linux-toolbox/zshrc, and replaced on every run of its zsh item. Keep your
# own settings in ~/.zshrc, after the line that reads this file, so they win over these.

# --- history: 50,000 lines in memory and 10,000 on disk, shared by every open shell ---
HISTFILE=${ZDOTDIR:-$HOME}/.zsh_history
HISTSIZE=50000
SAVEHIST=10000
setopt extended_history share_history hist_expire_dups_first hist_ignore_dups hist_ignore_space hist_verify

# --- plugins (antidote): zsh_plugins.txt beside this file, then yours in ~/.zsh_plugins.txt ---
# Suggestions come from history as you type: Right arrow or End accepts one, Tab still completes.
ZSH_AUTOSUGGEST_USE_ASYNC=1
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=20
# The bundle is rebuilt only when a list is newer than it, so a normal start sources one prepared file.
# Sourced outside the function below, since a plugin sourced in a function would keep its variables local.
linux_toolbox_bundle=${XDG_CACHE_HOME:-$HOME/.cache}/linux-toolbox/zsh_plugins.zsh
() {
	local antidote=${ZDOTDIR:-$HOME}/.antidote/antidote.zsh list
	local lists=($HOME/.config/linux-toolbox/zsh_plugins.txt(N) ${ZDOTDIR:-$HOME}/.zsh_plugins.txt(N))
	[[ -r $antidote ]] || return 0
	for list in $lists; do
		[[ $linux_toolbox_bundle -nt $list ]] && continue
		source $antidote
		mkdir -p ${linux_toolbox_bundle:h}
		# A plugin in both lists loads once.
		awk 'NF && $1 !~ /^#/ { $1 = $1; if (!seen[$0]++) print }' $lists | antidote bundle >|$linux_toolbox_bundle.new &&
			mv -f $linux_toolbox_bundle.new $linux_toolbox_bundle
		return 0
	done
}
if [[ -r $linux_toolbox_bundle ]]; then source $linux_toolbox_bundle; fi
unset linux_toolbox_bundle

# --- completion: from the saved cache, checked in full once a day ---
# make asks make itself for the targets, as bash does, so it also offers those that MAKEFILES or an include adds.
zstyle ':completion:*:make:*:targets' call-command true
autoload -Uz compinit
() {
	setopt local_options extended_glob
	local dump=${ZDOTDIR:-$HOME}/.zcompdump
	if [[ ! -f $dump || -n $dump(#qN.mh+24) ]]; then
		compinit
		# compinit leaves an unchanged cache as it is; mark it checked, or every shell would check it again.
		touch $dump
	else
		compinit -C
	fi
}

# --- aliases, as Ubuntu's ~/.bashrc has them ---
alias ls='ls --color=auto'
alias grep='grep --color=auto'
alias ll='ls -alF'
alias la='ls -A'
alias l='ls -CF'

# --- prompt: Starship, with your ~/.config/starship.toml when you have one ---
if [[ -z ${STARSHIP_CONFIG-} && ! -e $HOME/.config/starship.toml ]]; then
	export STARSHIP_CONFIG=$HOME/.config/linux-toolbox/starship.toml
fi
if (( $+commands[starship] )); then eval "$(starship init zsh)"; fi
EOF
)"

write_file "$config_dir/bashrc" "$(
	cat <<'EOF'
# Written by linux-toolbox to ~/.config/linux-toolbox/bashrc, and replaced on every run of its zsh item. Keep your
# own settings in ~/.bashrc, after the line that reads this file, so they win over these.

# Only for shells you type in.
case $- in *i*) ;; *) return ;; esac
# The tools' folders, in case ~/.bashrc reads this file before the line that adds them.
if [ -r "$HOME/.config/linux-toolbox/env.sh" ]; then . "$HOME/.config/linux-toolbox/env.sh"; fi

# History: 50,000 lines in memory and 10,000 on disk, with their times. Each command is saved as it ends, so
# every shell's commands reach the file; a shell that is open reads the others' at its next start.
HISTSIZE=50000
HISTFILESIZE=10000
HISTCONTROL=ignoreboth
HISTTIMEFORMAT='%F %T '
shopt -s histappend histverify
case "${PROMPT_COMMAND-} ${STARSHIP_PROMPT_COMMAND-}" in
*'history -a'*) ;;
*) PROMPT_COMMAND="history -a${PROMPT_COMMAND:+; $PROMPT_COMMAND}" ;;
esac

# Prompt: Starship, with your ~/.config/starship.toml when you have one.
if [ -z "${STARSHIP_CONFIG-}" ] && [ ! -e "$HOME/.config/starship.toml" ]; then
	export STARSHIP_CONFIG="$HOME/.config/linux-toolbox/starship.toml"
fi
if command -v starship >/dev/null; then eval "$(starship init bash)"; fi
EOF
)"

# Fetch missing plugins now and update antidote and the plugins, so the next zsh starts without waiting on them.
info "Installing or updating the zsh plugins..."
# shellcheck disable=SC2016
if output=$(zsh -fc 'source "$1/antidote.zsh" && antidote bundle <"$2" >/dev/null && antidote update' zsh \
	"$antidote_dir" "$config_dir/zsh_plugins.txt" 2>&1 </dev/null); then
	ok "zsh plugins installed"
else
	printf '%s\n' "$output" >&2
	notice "Could not update the zsh plugins; a new zsh fetches missing ones as it starts."
fi

# shellcheck disable=SC2016
zsh_hook='if [ -r "$HOME/.config/linux-toolbox/zshrc" ]; then . "$HOME/.config/linux-toolbox/zshrc"; fi'
# shellcheck disable=SC2016
bash_hook='if [ -r "$HOME/.config/linux-toolbox/bashrc" ]; then . "$HOME/.config/linux-toolbox/bashrc"; fi'
hook_comment='# linux-toolbox: plugins, completion, history and prompt; your own settings go below it'
added=

zshrc=$zdotdir/.zshrc
if [[ ! -s $zshrc ]]; then
	printf '%s\n%s\n' "$hook_comment" "$zsh_hook" >"$zshrc"
	added=1
elif ! grep -Fqx -- "$zsh_hook" "$zshrc"; then
	if confirm "$zshrc has its own setup. Replace it with the line that reads the toolbox's zsh setup? Yours is kept as a backup."; then
		backup=$zshrc.bak
		[[ ! -e $backup ]] || backup=$zshrc.bak.$(date +%Y%m%d%H%M%S)
		cp -p -- "$zshrc" "$backup"
		# gh release-flow's lines stay: they load its make targets, and it adds them only on its own runs.
		# Written into the same file, so its permissions and a link to it stay as they are.
		{
			printf '%s\n%s\n' "$hook_comment" "$zsh_hook"
			grep -F '/.config/make/release-flow' -- "$backup" || true
		} >"$zshrc"
		ok "Replaced $zshrc; the old one is $backup"
		added=1
	else
		notice "Kept $zshrc. To use the toolbox's zsh setup, put this line in it: $zsh_hook"
	fi
fi

# Ubuntu's /etc/zsh/zshrc runs a full compinit before ~/.zshrc, and the toolbox's zshrc runs its own, so skipping
# Ubuntu's nearly halves the time zsh takes to start. Only with the line above in ~/.zshrc: a zsh that skips it
# and runs no compinit of its own has no Tab completion. Other systems ignore the setting.
zshenv=$zdotdir/.zshenv
if grep -Fqxs -- "$zsh_hook" "$zshrc" && ! grep -Fqxs 'skip_global_compinit=1' "$zshenv"; then
	printf '\n%s\n%s\n' "# linux-toolbox: the toolbox's zshrc runs compinit; remove this line if ~/.zshrc stops reading it" \
		'skip_global_compinit=1' >>"$zshenv"
	added=1
fi

if ! grep -Fqxs -- "$bash_hook" "$HOME/.bashrc"; then
	printf '\n%s\n%s\n' "$hook_comment" "$bash_hook" >>"$HOME/.bashrc"
	added=1
fi

user=$(id -un)
login_shell=$(getent passwd "$user" | cut -d: -f7)
if [[ ${login_shell##*/} != zsh ]]; then
	zsh_path=$(command -v zsh)
	if confirm "Your login shell is ${login_shell:-not set}. Make zsh your login shell?"; then
		if sudo chsh -s "$zsh_path" "$user"; then
			ok "zsh is your login shell from your next login"
		else
			notice "Could not change your login shell; run: chsh -s $zsh_path"
		fi
	else
		notice "Kept ${login_shell:-the current shell} as your login shell; to switch later, run: chsh -s $zsh_path"
	fi
fi

ok "zsh and bash read $config_dir"
[[ -z $added ]] || notice "Open a new terminal to use the new prompt."
