#!/usr/bin/env bash
# Install the Starship prompt and its settings in ~/.config/linux-toolbox/starship.toml. The toolbox's bashrc, which
# the shell setup writes, starts Starship once that file is there.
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

for command in curl install sha256sum tar; do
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

toml=$config_dir/starship.toml
fresh=
[[ -e $toml ]] || fresh=1
cat >"$toml.new" <<'EOF'
# Written by linux-toolbox, and replaced on every run of its prompt item. Starship reads it only when there is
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
mv -f "$toml.new" "$toml"
ok "Starship settings in $toml"
[[ -z $fresh ]] || notice "Open a new terminal to use the new prompt."
