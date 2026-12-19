#!/usr/bin/env bash
# =============================================================================
# Common Linux Tools Installation
# 2026 Miguel Mariz (mordilloSan)
# =============================================================================
set -euo pipefail

export DEBIAN_FRONTEND=noninteractive

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]}")/lib.sh"

# ---------- Distro Detection ----------
DISTRO=""
PKG_MGR=""
select_package_manager() {
	local family=" $1 ${2:-} "
	PKG_MGR=""

	if command -v apt-get >/dev/null 2>&1 && command -v dpkg >/dev/null 2>&1 &&
		[[ "$family" == *" debian "* || "$family" == *" ubuntu "* ]]; then
		PKG_MGR=apt
	elif command -v dnf >/dev/null 2>&1 && command -v rpm >/dev/null 2>&1 &&
		[[ "$family" == *" fedora "* || "$family" == *" rhel "* ]]; then
		PKG_MGR=dnf
	fi
}

detect_distro() {
	local ID="" ID_LIKE=""
	if [[ -f /etc/os-release ]]; then
		# shellcheck disable=SC1091
		. /etc/os-release
	elif [[ -f /etc/debian_version ]]; then
		ID=debian
	elif [[ -f /etc/redhat-release ]]; then
		ID=rhel
	fi
	DISTRO="${ID:-unknown}"
	select_package_manager "$DISTRO" "$ID_LIKE"
}

# ---------- Package helpers ----------
# Check if a package is already installed
pkg_installed() {
	if [[ "$PKG_MGR" == apt ]]; then
		[[ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null)" == "install ok installed" ]]
	else
		rpm -q "$1" &>/dev/null
	fi
}

pkg_install() {
	local package output
	local -a installer
	for package; do
		info "Installing or updating ${package}..."
		if [[ "$PKG_MGR" == apt ]]; then
			installer=(apt-get -o DPkg::Lock::Timeout=300 install -y -qq "$package")
		else
			# --best: Fedora's dnf otherwise skips upgrades of packages that are already installed.
			installer=("$PKG_MGR" install -y -q --best "$package")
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
install_packages() {
	if [[ -z "$PKG_MGR" ]]; then
		fail "Unsupported distribution: ${DISTRO}"
	fi

	local packages=(git gh make tar gzip)
	# Node.js 25 and newer need libatomic.
	[[ "$PKG_MGR" == apt ]] && packages+=(xz-utils libatomic1) || packages+=(xz libatomic)
	if ! command -v awk >/dev/null 2>&1; then
		[[ "$PKG_MGR" == apt ]] && packages+=(mawk) || packages+=(gawk)
	fi

	local bootstrap=()
	pkg_installed ca-certificates || bootstrap+=(ca-certificates)
	# A Snap curl cannot write outside the home folder, so install the distro curl.
	case $(command -v curl || true) in "" | /snap/*) bootstrap+=(curl) ;; esac
	if ((${#bootstrap[@]})); then
		if [[ "$PKG_MGR" == apt ]]; then
			info "Updating package lists..."
			apt_update
		fi
		pkg_install "${bootstrap[@]}"
	fi

	# GitHub's repository avoids obsolete distro builds and is signed by its keyring.
	info "Configuring the GitHub CLI repository..."
	if [[ "$PKG_MGR" == apt ]]; then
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
			install -d -m 755 /etc/apt/keyrings /etc/apt/sources.list.d
			curl -fsSL --speed-limit 1 --speed-time 60 https://cli.github.com/packages/githubcli-archive-keyring.gpg \
				-o /etc/apt/keyrings/githubcli-archive-keyring.gpg
			chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
			printf '%s\n' "$source_line" >"$source_file"
		fi
		apt_update
	else
		local repo_file=/etc/yum.repos.d/gh-cli.repo repo
		repo=$(curl -fsSL --speed-limit 1 --speed-time 60 https://cli.github.com/packages/rpm/gh-cli.repo)
		if [[ -e $repo_file && $(<"$repo_file") != "$repo" ]] &&
			! confirm "$repo_file has different content. Replace it with the official GitHub CLI repository?"; then
			notice "Kept the existing GitHub CLI repository"
		else
			install -d -m 755 /etc/yum.repos.d
			printf '%s\n' "$repo" >"$repo_file"
		fi
	fi
	ok "GitHub CLI repository configured"

	pkg_install "${packages[@]}"
}

# ---------- Main ----------
main() {
	require_root
	detect_distro
	info "Detected distribution: $BOLD$DISTRO$RESET"

	install_packages
}

if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
	main "$@"
fi
