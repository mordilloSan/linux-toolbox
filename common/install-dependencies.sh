#!/usr/bin/env bash
# Install the system packages the other steps need: git, the GitHub CLI from its own repository, make and the
# archive tools.
# Usage: sudo bash install-dependencies.sh [--sources]
#   --sources  only add the GitHub CLI repository and its key, without updating the package lists or installing
#              the packages: install.sh adds every repository first, then updates the lists once
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=common/lib.sh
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

# ---------- Packages ----------
# The key that signs the GitHub CLI packages: the second of the two that GitHub lists at the top of
# https://github.com/cli/cli/blob/trunk/docs/install_linux.md. The first expired on 2026-09-05; GitHub's keyring
# still carries it, and the toolbox leaves it out.
gh_key_fingerprint=7F38BBB59D064DBCB3D84D725612B36462313325

# Download GitHub's keyring and write that one key from it to the given file, with --armor as text for rpm.
# Whatever else the keyring holds is not installed. Stop when the key is not in it: GitHub then signs with a
# newer one, whose fingerprint goes above.
fetch_gh_key() {
	local file=$1 format=${2:-}
	fetch_url https://cli.github.com/packages/githubcli-archive-keyring.gpg -o "$tmp_dir/download"
	# Its own folder for gpg: under sudo HOME may be the user's, where gpg would leave files owned by root.
	# The import's own result is not used: what counts is that the export finds the key.
	gpg --homedir "$tmp_dir" --batch --import "$tmp_dir/download" &>/dev/null || true
	gpg --homedir "$tmp_dir" --batch ${format:+"$format"} --export "$gh_key_fingerprint" >"$file" 2>/dev/null || true
	[[ -s $file ]] ||
		fail "The keyring from cli.github.com does not hold the GitHub CLI signing key the toolbox knows; the repository was left as it was."
}

# Print an apt source file without what does not change the source: PackageKit (GNOME Software's Software
# Repositories) rewrites every file with a slash after each URL, a space at the end of each line and blank lines.
apt_source_text() {
	sed -E 's#[[:space:]]+$##; s#(https?://[^[:space:]]*[^/[:space:]])/+([[:space:]]|$)#\1\2#; /^$/d' -- "$1"
}

# Add GitHub's repository for the GitHub CLI, after the few packages that doing so needs.
add_gh_repository() {
	local bootstrap=()
	pkg_installed ca-certificates || bootstrap+=(ca-certificates)
	# A Snap curl cannot write outside the home folder, so install the distro curl.
	case $(command -v curl || true) in "" | /snap/*) bootstrap+=(curl) ;; esac
	# gpg takes the GitHub CLI signing key out of GitHub's keyring.
	if ! command -v gpg >/dev/null; then
		[[ "$pkg_manager" == apt ]] && bootstrap+=(gpg) || bootstrap+=(gnupg2)
	fi
	if ((${#bootstrap[@]})); then
		if [[ "$pkg_manager" == apt ]]; then
			info "Updating package lists..."
			# shellcheck disable=SC2119 # as root: nothing goes in front of apt-get
			apt_update
		fi
		pkg_install "${bootstrap[@]}"
	fi

	# GitHub's repository avoids obsolete distro builds and is signed by its keyring.
	info "Configuring the GitHub CLI repository..."
	tmp_dir=$(mktemp -d)
	trap 'rm -rf -- "$tmp_dir"' EXIT
	if [[ "$pkg_manager" == apt ]]; then
		# In apt's current format (deb822), which apt asks for: it offers to modernize a .list file at every update.
		local source_file=/etc/apt/sources.list.d/github-cli.sources source_line
		source_line="Types: deb
URIs: https://cli.github.com/packages
Suites: stable
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/githubcli-archive-keyring.gpg"
		# Another file may already hold this source, e.g. github-cli.list, the older format that GitHub's own
		# instructions and earlier versions of this script wrote.
		if grep -qsE --exclude=github-cli.sources '^[^#]*cli\.github\.com/packages' \
			/etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; then
			notice "Kept the GitHub CLI repository that is already configured"
		elif [[ -e $source_file && $(apt_source_text "$source_file") != "$source_line" ]] &&
			! confirm "$source_file has different content. Replace it with the official GitHub CLI source?"; then
			notice "Kept the existing GitHub CLI repository"
		else
			fetch_gh_key "$tmp_dir/keyring"
			install -d -m 755 /etc/apt/keyrings /etc/apt/sources.list.d
			install -m 644 "$tmp_dir/keyring" /etc/apt/keyrings/githubcli-archive-keyring.gpg
			[[ ! -e $source_file || $(apt_source_text "$source_file") == "$source_line" ]] || backup_file "$source_file"
			printf '%s\n' "$source_line" >"$source_file"
		fi
	else
		local repo_file=/etc/yum.repos.d/gh-cli.repo repo output
		repo=$(fetch_url https://cli.github.com/packages/rpm/gh-cli.repo)
		if [[ -e $repo_file && $(<"$repo_file") != "$repo" ]] &&
			! confirm "$repo_file has different content. Replace it with the official GitHub CLI repository?"; then
			notice "Kept the existing GitHub CLI repository"
		else
			# Import the checked key, so dnf -y does not accept whatever key it downloads. When rpm refuses it,
			# dnf imports the keys the repository names, as it did before this check.
			fetch_gh_key "$tmp_dir/keyring.asc" --armor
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
}

install_packages() {
	# ca-certificates is installed above when it is missing, and here it is updated with the rest: the steps
	# that follow download from sites that a machine not updated for years may no longer trust.
	local packages=(ca-certificates git gh make tar gzip)
	# Node.js 25 and newer need libatomic.
	[[ "$pkg_manager" == apt ]] && packages+=(xz-utils libatomic1) || packages+=(xz libatomic)
	if ! command -v awk >/dev/null 2>&1; then
		[[ "$pkg_manager" == apt ]] && packages+=(mawk) || packages+=(gawk)
	fi

	# install.sh runs this script with --sources first, adds the other repositories, updates apt's lists once
	# and then says so with LINUX_TOOLBOX_APT_FRESH=1: the repository is there, and the lists have it.
	if [[ ${LINUX_TOOLBOX_APT_FRESH:-0} != 1 ]]; then
		add_gh_repository
		# shellcheck disable=SC2119 # as root: nothing goes in front of apt-get
		[[ "$pkg_manager" != apt ]] || apt_update
	fi
	pkg_install "${packages[@]}"
}

# ---------- Main ----------
# In a function that only a direct run calls: the tests read this file to try its functions one by one.
main() {
	require_root
	require_distro
	info "Detected distribution: $BOLD$distro_name$RESET"

	if [[ ${1:-} == --sources ]]; then
		add_gh_repository
	else
		install_packages
	fi
}

if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
	main "$@"
fi
