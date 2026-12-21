#!/usr/bin/env bash
# Install the Starship prompt in /usr/local/bin, and its settings in ~/.config/linux-toolbox/starship.toml: in
# /etc/linux-toolbox/starship.toml for every user, in an image's part. The toolbox's bashrc, which the shell
# setup writes, starts Starship once that file is there.
set -euo pipefail

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=common/lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }
require_user
require_commands curl install sha256sum tar

require_arch

config_dir=$HOME/.config/linux-toolbox
! image_part || config_dir=$image_root/etc/linux-toolbox
mkdir -p "$HOME/.cache" "$config_dir"
tmp_dir=$(mktemp -d "$HOME/.cache/linux-toolbox.XXXXXX")
trap 'rm -rf "$tmp_dir"' EXIT

# Starship from its latest release, checked against the checksum published beside it: the system part. Its
# settings, in your home folder, are the user part; an image's part writes them for every user.
if system_part && wanted starship; then
	info "Installing or updating Starship..."
	url=https://github.com/starship/starship/releases/latest/download/starship-$machine_arch-unknown-linux-musl.tar.gz
	checksum=$(fetch_url "$url.sha256")
	checksum=${checksum%%[[:space:]]*}
	[[ $checksum =~ ^[0-9a-f]{64}$ ]] || fail "Could not verify the latest Starship release."
	fetch_url "$url" -o "$tmp_dir/starship.tar.gz"
	printf '%s  %s\n' "$checksum" "$tmp_dir/starship.tar.gz" | sha256sum --check --quiet
	tar -xzf "$tmp_dir/starship.tar.gz" -C "$tmp_dir" starship
	install_bin "$tmp_dir/starship" starship
	ok "Starship installed"
fi

user_part || image_part || exit 0
toml=$config_dir/starship.toml
fresh=
[[ -e $toml ]] || fresh=1
cat >"$toml.new" <<'EOF'
# Written by linux-toolbox, and replaced on every run of its prompt item. Starship reads it only when there is
# no ~/.config/starship.toml of your own.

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
