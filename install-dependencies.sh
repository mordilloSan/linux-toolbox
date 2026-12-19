#!/usr/bin/env bash
# Install the system packages the other steps need: git, the GitHub CLI from its own repository, make and the
# archive tools.
# Usage: sudo bash install-dependencies.sh
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }

# ---------- Package helpers ----------
pkg_install() {
	local package output
	local -a installer
	for package; do
		info "Installing or updating ${package}..."
		if [[ "$pkg_manager" == apt ]]; then
			installer=(apt-get -o DPkg::Lock::Timeout=300 install -y -qq "$package")
		else
			# --best: Fedora's dnf otherwise skips upgrades of packages that are already installed.
			installer=("$pkg_manager" install -y -q --best "$package")
		fi
		if ! output=$("${installer[@]}" 2>&1); then
			printf '%s\n' "$output" >&2
			fail "Failed to install ${package}"
		fi
		ok "${package} installed"
	done
}

# apt-get update ignores DPkg::Lock::Timeout, so wait while another apt refreshes the lists.
apt_update() {
	local output tries=0
	# LC_ALL=C: sudo keeps the user's language, and the lock check below matches apt's English text.
	until output=$(LC_ALL=C apt-get update -qq 2>&1 >/dev/null); do
		if [[ $output != *'Could not get lock'* ]] || ((++tries >= 30)); then
			printf '%s\n' "$output" >&2
			fail "Failed to update package lists"
		fi
		sleep 10
	done
	[[ -z $output ]] || printf '%s\n' "$output" >&2
}

# ---------- Packages ----------
# The keys that sign the GitHub CLI packages, as GitHub lists them at the top of
# https://github.com/cli/cli/blob/trunk/docs/install_linux.md: the first expired on 2026-09-05 and is still in
# the keyring, the second signs the repository now.
gh_key_fingerprints=(2C6106201985B60E6C7AC87323F3D4EA75716059 7F38BBB59D064DBCB3D84D725612B36462313325)

# Succeeds when the keyring file holds GitHub's keys and no other: each primary key in it must be one of those
# above. A key that GitHub adds later stops the step until its fingerprint is listed here.
gh_key_trusted() {
	local found fingerprint
	# Its own folder for gpg: under sudo HOME may be the user's, where gpg would leave files owned by root.
	found=$(gpg --homedir "$tmp_dir" --with-colons --show-keys "$1" 2>/dev/null |
		awk -F: '$1 == "pub" || $1 == "sub" {primary = ($1 == "pub")} $1 == "fpr" && primary {print $10; primary = 0}')
	[[ -n $found ]] || return 1
	for fingerprint in $found; do
		[[ " ${gh_key_fingerprints[*]} " == *" $fingerprint "* ]] || return 1
	done
}

# Download GitHub's keyring to the given file, and stop unless every key in it is one of GitHub's.
fetch_gh_key() {
	fetch_url "$1" -o "$2"
	gh_key_trusted "$2" ||
		fail "The GitHub CLI signing key from ${1%/*} is not one the toolbox knows; the repository was left as it was."
}

install_packages() {
	# ca-certificates is installed below when it is missing, and here it is updated with the rest: the steps
	# that follow download from sites that a machine not updated for years may no longer trust.
	local packages=(ca-certificates git gh make tar gzip)
	# Node.js 25 and newer need libatomic.
	[[ "$pkg_manager" == apt ]] && packages+=(xz-utils libatomic1) || packages+=(xz libatomic)
	if ! command -v awk >/dev/null 2>&1; then
		[[ "$pkg_manager" == apt ]] && packages+=(mawk) || packages+=(gawk)
	fi

	local bootstrap=()
	pkg_installed ca-certificates || bootstrap+=(ca-certificates)
	# A Snap curl cannot write outside the home folder, so install the distro curl.
	case $(command -v curl || true) in "" | /snap/*) bootstrap+=(curl) ;; esac
	# gpg reads the fingerprints of the GitHub CLI signing key.
	if ! command -v gpg >/dev/null; then
		[[ "$pkg_manager" == apt ]] && bootstrap+=(gpg) || bootstrap+=(gnupg2)
	fi
	if ((${#bootstrap[@]})); then
		if [[ "$pkg_manager" == apt ]]; then
			info "Updating package lists..."
			apt_update
		fi
		pkg_install "${bootstrap[@]}"
	fi

	# GitHub's repository avoids obsolete distro builds and is signed by its keyring.
	info "Configuring the GitHub CLI repository..."
	tmp_dir=$(mktemp -d)
	trap 'rm -rf -- "$tmp_dir"' EXIT
	if [[ "$pkg_manager" == apt ]]; then
		local source_file=/etc/apt/sources.list.d/github-cli.list source_line
		source_line="deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main"
		# Another file may already hold this source, e.g. github-cli.sources written by apt modernize-sources.
		if grep -qsE --exclude=github-cli.list '^[^#]*cli\.github\.com/packages' \
			/etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; then
			notice "Kept the GitHub CLI repository that is already configured"
		elif [[ -e $source_file && $(<"$source_file") != "$source_line" ]] &&
			! confirm "$source_file has different content. Replace it with the official GitHub CLI source?"; then
			notice "Kept the existing GitHub CLI repository"
		else
			# On every run: GitHub replaces its key from time to time, and apt refuses a repository signed by a
			# key that the keyring lacks.
			fetch_gh_key https://cli.github.com/packages/githubcli-archive-keyring.gpg "$tmp_dir/keyring"
			install -d -m 755 /etc/apt/keyrings /etc/apt/sources.list.d
			install -m 644 "$tmp_dir/keyring" /etc/apt/keyrings/githubcli-archive-keyring.gpg
			[[ ! -e $source_file || $(<"$source_file") == "$source_line" ]] || backup_file "$source_file"
			printf '%s\n' "$source_line" >"$source_file"
		fi
		apt_update
	else
		local repo_file=/etc/yum.repos.d/gh-cli.repo repo output
		repo=$(fetch_url https://cli.github.com/packages/rpm/gh-cli.repo)
		if [[ -e $repo_file && $(<"$repo_file") != "$repo" ]] &&
			! confirm "$repo_file has different content. Replace it with the official GitHub CLI repository?"; then
			notice "Kept the existing GitHub CLI repository"
		else
			# Import the checked key, so dnf -y does not accept whatever key it downloads. When rpm refuses the
			# file, dnf imports the key the repository names, as it did before this check: the same file.
			fetch_gh_key https://cli.github.com/packages/githubcli-archive-keyring.asc "$tmp_dir/keyring.asc"
			if ! output=$(rpm --import "$tmp_dir/keyring.asc" 2>&1); then
				printf '%s\n' "$output" >&2
				notice "rpm did not import the GitHub CLI signing key; dnf imports it with the first package"
			fi
			[[ ! -e $repo_file || $(<"$repo_file") == "$repo" ]] || backup_file "$repo_file"
			install -d -m 755 /etc/yum.repos.d
			printf '%s\n' "$repo" >"$repo_file"
		fi
	fi
	ok "GitHub CLI repository configured"

	pkg_install "${packages[@]}"
}

# ---------- Main ----------
# In a function that only a direct run calls: the tests read this file to try its functions one by one.
main() {
	require_root
	require_distro
	info "Detected distribution: $BOLD$distro_name$RESET"

	install_packages
}

if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
	main "$@"
fi
