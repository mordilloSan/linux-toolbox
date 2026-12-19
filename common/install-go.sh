#!/usr/bin/env bash
# Install the current stable Go system-wide.
# Usage: sudo bash install-go.sh
set -euo pipefail

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=common/lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }
require_root

version=$(fetch_url 'https://go.dev/VERSION?m=text' | sed -n '1s/^go//p')
[[ $version =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || fail "Invalid Go version returned by go.dev: $version"

require_arch

# Go's official location. Other versions per project come from Go itself (GOTOOLCHAIN, go.mod).
go_root=/usr/local/go
# Earlier versions of this script kept Go in versioned folders here; they are migrated and removed.
old_versions_dir=/usr/local/go-versions

# Variables intentionally expand in future login shells.
# shellcheck disable=SC2016
profile_line='export PATH="/usr/local/go/bin:$HOME/go/bin:$PATH"'
# shellcheck disable=SC2016
old_profile_line='export PATH="/usr/local/go-versions/current/bin:$HOME/go/bin:$PATH"'
conflicts=()
owned=
if [[ -e /etc/profile.d/go.sh ]]; then
	case $(</etc/profile.d/go.sh) in
	"$profile_line" | "$old_profile_line") owned=1 ;;
	*) conflicts+=(/etc/profile.d/go.sh) ;;
	esac
fi
# A Go in /usr/local/go is ours to update only when our profile line is in place; otherwise someone else put it there.
[[ -n $owned || ! -e $go_root ]] || conflicts+=("$go_root")
for existing in /usr/local/bin/go /usr/bin/go "$(command -v go || true)"; do
	[[ -n $existing && -x $existing ]] || continue
	case $(readlink -f "$existing") in
	"$(readlink -m "$go_root")"/* | "$(readlink -m "$old_versions_dir")"/*) continue ;;
	esac
	[[ " ${conflicts[*]} " == *" $existing "* ]] && continue
	conflicts+=("$existing")
done
if ((${#conflicts[@]})) &&
	! confirm "Existing Go setup found: ${conflicts[*]}. Install Go $version as the default and replace $go_root, /usr/local/bin/go and /etc/profile.d/go.sh?"; then
	notice "Kept the existing Go setup"
	exit 0
fi

installed=$(sed -n '1s/^go//p' "$go_root/VERSION" 2>/dev/null || true)
if [[ $installed != "$version" ]]; then
	# Unpack next to /usr/local/go (same filesystem), then swap with two renames,
	# so a failed download or unpack never leaves the machine without a working Go.
	tmp_dir=$(mktemp -d "$go_root.new.XXXXXX")
	trap 'rm -rf "$tmp_dir"' EXIT
	fetch_url "https://go.dev/dl/go$version.linux-$go_arch.tar.gz" -o "$tmp_dir/go.tar.gz"
	tar -C "$tmp_dir" -xzf "$tmp_dir/go.tar.gz"
	[[ ! -e $go_root && ! -L $go_root ]] || mv "$go_root" "$tmp_dir/old"
	mv "$tmp_dir/go" "$go_root"
fi

# A profile file with other content is replaced only after a yes to the question above.
[[ ! -e /etc/profile.d/go.sh || -n $owned ]] || backup_file /etc/profile.d/go.sh
printf '%s\n' "$profile_line" >/etc/profile.d/go.sh
chmod 644 /etc/profile.d/go.sh
ln -sfn "$go_root/bin/go" /usr/local/bin/go
ln -sfn "$go_root/bin/gofmt" /usr/local/bin/gofmt
rm -rf "$old_versions_dir"
if [[ $installed == "$version" ]]; then
	ok "Go $version is already up to date"
elif [[ -n $installed ]]; then
	ok "Go updated from $installed to $version"
else
	ok "Go $version installed"
fi
