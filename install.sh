#!/usr/bin/env bash
set -euo pipefail

ai_tools_script=
# The folder of a checkout's install.sh, with the toolbox's other files beside it. Empty when it is piped in.
script_dir=
if [[ -n ${BASH_SOURCE[0]:-} && -f ${BASH_SOURCE[0]} ]]; then
	script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
fi

usage() {
	cat <<'EOF'
Usage: bash install.sh [-h | --help]
   or: curl -fsSL https://setup.engmariz.com | bash

Asks for a full or a partial install, shows what is installed, then installs or updates the
components: the suggested ones on a server and every one on a desktop (full), or the ones you
choose (partial).
Run it as your regular user; it uses sudo where it needs root.

The installer takes no options. These environment variables answer its questions:
  LINUX_TOOLBOX_NONINTERACTIVE=1            no menu and no questions: the suggested components,
                                            and anything you set up yourself is kept
  LINUX_TOOLBOX_ENVIRONMENT=server|desktop  the environment, without being asked
  LINUX_TOOLBOX_SCOPE=full|partial          the scope, without being asked; full with no menu takes every
                                            item, the ones that remove parts of the system too, but the
                                            Yaru look, which only a tick in the Partial list takes
  LINUX_TOOLBOX_PART=system|user|image      one part of the setup, with no menu and no questions: system
                                            (packages and system files) as root, as an OS installer's last
                                            step, then user (your settings and home folder) as you, without
                                            sudo, as at the first login. Git setup waits for a later run.
                                            image, as root, is the system part with the desktop's settings
                                            as the defaults of every user, so no login has anything to do
  LINUX_TOOLBOX_DOWNLOADS=/a/folder         downloads made beforehand: a file named by the SHA-256 of its
                                            address is taken from there, with no network; any other
                                            address is downloaded as ever
  LINUX_TOOLBOX_ITEMS='packages firefox'    the items to take, by key and with no menu, in place of the
                                            suggested ones: packages go node shell prompt release claude
                                            codex aisetup git cleanup, and on a desktop upgrade firefox vscode
                                            claude-desktop chatgpt libreoffice software-next software budslink
                                            gnome extensions look yaru boot updaters debloat
  LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE=1       leave the AI agents' guidance, permission rules and hooks alone
EOF
}

# Print one of the toolbox's files, named by its path in the checkout (common/lib.sh). This one reads the files
# beside a checkout's install.sh. A release's install.sh has them all inside it, in a toolbox_file that the
# bundle script puts after this one, so it downloads no part of the toolbox and ignores the files beside it.
toolbox_file() {
	[[ -n $script_dir && -f $script_dir/$1 ]] || return
	cat -- "$script_dir/$1"
}

readonly LINE=' ───────────────────────────────────────────────────────'

# Print a script with lib.sh in front of it, ready for bash to run.
load_script() {
	local text
	text=$(toolbox_file "$1") || fail "Unable to read $1."
	printf '%s\n%s\n' "$lib" "$text"
}

banner() {
	printf '\n%s%s%s\n %s%s%s\n%s%s%s\n' \
		"$GREEN" "$LINE" "$RESET" "$BOLD" "$1" "$RESET" "$GREEN" "$LINE" "$RESET"
}

step() {
	printf '\n %s[%s INFO %s]%s %s\n' "$GREY" "$BOLD" "$GREY" "$RESET" "$1"
}

selected() { [[ " $components " == *" $1 "* ]]; }

# The desktop items, in the order they run: apps before the dock pins them.
desktop_keys=(upgrade firefox vscode claude-desktop chatgpt libreoffice software-next software budslink gnome extensions
	look yaru boot updaters debloat)
desktop_labels=('System upgrade: apt upgrade and autoremove' 'Firefox .deb from the Mozilla repository'
	'VS Code .deb from the Microsoft repository' 'Claude Desktop .deb from the Anthropic repository'
	'ChatGPT repository from OpenAI, no install'
	'LibreOffice .debs: Writer, Calc, Impress, scanner' 'Software Next: GNOME Software from FlatPark'
	'GNOME Software: apt, Flathub and FlatPark apps'
	'BudsLink Flatpak: earbud battery and controls' 'GNOME upstream: session, dock, AppIndicator'
	'GNOME extensions: Battery Meter, Vitals, settings' 'GNOME look: Adwaita, window buttons, dock pins'
	"Yaru look: Ubuntu's icons and orange accent"
	"Boot screen: maker's logo, hidden GRUB menu" 'Updater cleanup: Software Updater, notices'
	'Desktop cleanup: telemetry, crash reports, Help')
# The desktop steps with a user half (settings, launchers, extensions, files in your home folder).
# Every step has a system half.
desktop_user_steps=(firefox vscode libreoffice gnome extensions look yaru debloat)

# Succeeds when the component has something to do in this run's part (LINUX_TOOLBOX_PART). The AI agents and
# Git setup wait for a run of every part.
in_part() {
	case $part:$1 in
	all:*) return 0 ;;
	*:claude | *:codex | *:git | system:node | system:release | system:aisetup) return 1 ;;
	# Each of these belongs to one account: an image has none of its own.
	image:node | image:release | image:aisetup) return 1 ;;
	user:cleanup | user:packages | user:shell) return 1 ;;
	user:*) [[ " ${desktop_keys[*]} " != *" $1 "* || " ${desktop_user_steps[*]} " == *" $1 "* ]] ;;
	*) return 0 ;;
	esac
}
desktop_titles=('System upgrade' Firefox 'VS Code' 'Claude Desktop' 'ChatGPT repository' LibreOffice 'Software Next'
	'GNOME Software' BudsLink 'Upstream GNOME Shell' 'GNOME extensions' 'GNOME look' 'Yaru look' 'Boot screen' 'Updater cleanup' 'Desktop cleanup')
desktop_script=
# 1 where the Yaru look is the one desktop item on the list: with dnf, which runs no other.
yaru_alone=0

# Set environment to server or desktop. LINUX_TOOLBOX_ENVIRONMENT answers without asking. With no terminal,
# or LINUX_TOOLBOX_NONINTERACTIVE=1, it is server, as it was before the desktop items existed.
choose_environment() {
	local names=(server desktop) menu_rows menu_cursor=0
	menu_rows=('Server   command-line tools' 'Desktop  the same, plus desktop apps and GNOME setup')
	case ${LINUX_TOOLBOX_ENVIRONMENT:-} in
	server | desktop) environment=$LINUX_TOOLBOX_ENVIRONMENT ;;
	'')
		if open_terminal; then
			# A graphical session suggests a desktop. Over SSH there is none, so server comes first.
			[[ -z ${XDG_CURRENT_DESKTOP:-} ]] || menu_cursor=1
			menu one Environment 'Up/Down or 1/2 choose, Enter confirms'
			exec 3>&-
		fi
		environment=${names[menu_cursor]}
		;;
	*) fail "LINUX_TOOLBOX_ENVIRONMENT is '$LINUX_TOOLBOX_ENVIRONMENT'; use server or desktop." ;;
	esac
	if [[ $environment == desktop && $pkg_manager != apt ]]; then
		notice "The desktop items need apt, all but the Yaru look; showing it with the server items."
		environment=server yaru_alone=1
	fi
	ok "Environment: $environment"
}

# Set scope to full or partial. A full server install is every suggested item; a full desktop install is every
# item. A partial one asks which. With no terminal, or LINUX_TOOLBOX_NONINTERACTIVE=1, scope is suggested: the
# suggested items of either environment, with nothing asked.
choose_scope() {
	local names=(full partial) menu_rows menu_cursor=0
	menu_rows=('Full     every suggested item, listed before it runs' 'Partial  choose the items from the list')
	# Every desktop item includes the ones that remove parts of the system, so Enter alone does not take it.
	if [[ $environment == desktop ]]; then
		menu_rows[0]='Full     every item, the ones that remove parts of the system too'
		menu_cursor=1
	fi
	scope=suggested
	case ${LINUX_TOOLBOX_SCOPE:-} in
	full | partial) scope=$LINUX_TOOLBOX_SCOPE ;;
	'')
		if open_terminal; then
			menu one "${environment^} install" 'Up/Down or 1/2 choose, Enter confirms'
			exec 3>&-
			scope=${names[menu_cursor]}
		fi
		;;
	*) fail "LINUX_TOOLBOX_SCOPE is '$LINUX_TOOLBOX_SCOPE'; use full or partial." ;;
	esac
}

# Succeeds when the agent is installed. Claude Code also comes inside the VS Code extension and Claude Desktop,
# which read the same ~/.claude, so the AI setup applies to them even without the CLI.
agent_present() {
	! command -v "$1" >/dev/null || return 0
	[[ $1 == claude && -n $(bundled_claude) ]]
}

# Print "installed", or which of the given commands are missing.
installed_state() {
	local command missing=()
	for command; do
		command -v "$command" >/dev/null || missing+=("$command")
	done
	if ((${#missing[@]})); then
		echo "missing: ${missing[*]}"
	else
		echo installed
	fi
}

# Print the first line of a command's version output, or "not installed".
version_state() {
	local version
	command -v "$1" >/dev/null || {
		echo 'not installed'
		return
	}
	version=$("$@" 2>/dev/null | head -n 1) || true
	echo "${version:-installed}"
}

# Set the caller's git_state to the Git identity and GitHub sign-in, and git_ready=1 when both are set.
read_git_state() {
	local name email account signed_in=0
	command -v git >/dev/null || {
		git_state='git not installed'
		return
	}
	name=$(git config --global --get user.name || true)
	email=$(git config --global --get user.email || true)
	# From gh's own files, without asking GitHub (gh auth status does, which takes about half a second). A token
	# GitHub has since revoked still reads as signed in here; the Git step finds that out.
	if command -v gh >/dev/null && gh auth token --hostname github.com >/dev/null 2>&1 </dev/null; then
		signed_in=1
		account=$(gh config get --host github.com user 2>/dev/null </dev/null || true)
	fi
	if [[ -n $name && -n $email ]]; then git_state=$name; else git_state='no identity'; fi
	if ((! signed_in)); then
		git_state+=', not signed in to GitHub'
	elif [[ -n $account ]]; then
		git_state+=", GitHub $account"
	else
		git_state+=', signed in to GitHub'
	fi
	[[ -z $name || -z $email ]] || ((! signed_in)) || git_ready=1
}

# Show every component with its detected state. A partial install then reads the selection.
choose_components() {
	local keys labels states i agent ai_agents=() git_state='' git_ready=0 interactive=1 state_dir
	keys=(packages go node shell prompt release claude codex aisetup git)
	labels=('System packages: git, gh, make, tar' Go 'Node.js LTS through nvm'
		'Shell tools: jq, ShellCheck, rg, shfmt' 'Prompt: Starship and history in bash' 'GitHub release flow'
		'Claude Code' 'Codex CLI'
		'AI setup: skills, plugins, guidance, guardrails' 'Git identity and GitHub sign-in')
	step "Checking what is installed"
	# Every check runs at once, each into its own file, and the menu waits for the slowest.
	for agent in claude codex; do
		! agent_present "$agent" || ai_agents+=("$agent")
	done
	if ((${#ai_agents[@]})); then
		ai_tools_script=$(load_script common/install-ai-tools.sh)
	fi
	if [[ $environment == desktop ]] || ((yaru_alone)); then
		desktop_script=$(load_script desktop/install-desktop.sh)
	fi
	state_dir=$(mktemp -d)
	in_background() {
		local name=$1
		shift
		"$@" >"$state_dir/$name" 2>/dev/null </dev/null &
	}
	# 'gh extension list' needs a login; the extension's own help does not.
	release_state() {
		if command -v gh >/dev/null && gh release-flow --help >/dev/null 2>&1; then echo installed; else echo 'not installed'; fi
	}
	# The AI script knows what its setup installs, so it reports whether an installed agent has it all.
	ai_status() {
		local state=''
		((${#ai_agents[@]})) || {
			echo 'no agent installed'
			return
		}
		if [[ -n $ai_tools_script ]]; then
			state=$(bash -c "$ai_tools_script" -- --status "${ai_agents[@]}") || state=
		fi
		echo "${state:-unknown}"
	}
	# The menu needs git_ready too, which goes to a file of its own.
	git_status() {
		read_git_state
		echo "$git_state"
		echo "$git_ready" >"$state_dir/git_ready"
	}
	# GOTOOLCHAIN=local: show the installed Go, not a toolchain that a project in this folder asks for.
	# The agents print their name around the version; the label already says it.
	go_version() { GOTOOLCHAIN=local version_state go env GOVERSION; }
	claude_version() { version_state claude --version | sed 's/ (Claude Code)$//'; }
	codex_version() { version_state codex --version | sed 's/^codex-cli //'; }
	in_background packages installed_state git gh make tar
	in_background go go_version
	in_background node version_state node --version
	in_background shell installed_state jq shellcheck shfmt rg actionlint
	in_background prompt installed_state starship
	in_background release release_state
	in_background claude claude_version
	in_background codex codex_version
	in_background aisetup ai_status
	in_background git git_status
	[[ -z $desktop_script ]] || in_background desktop bash -c "$desktop_script" -- --status
	wait
	git_ready=$(<"$state_dir/git_ready")
	states=()
	for i in "${!keys[@]}"; do
		states+=("$(<"$state_dir/${keys[i]}")")
	done
	local -A desktop_state=()
	local name state kept_keys=() kept_labels=() kept_states=()
	if [[ $environment == desktop ]]; then
		# A desktop gets no AI agents from the installer: it leaves the Claude Code and Codex CLI items out.
		for i in "${!keys[@]}"; do
			[[ ${keys[i]} != claude && ${keys[i]} != codex ]] || continue
			kept_keys+=("${keys[i]}")
			kept_labels+=("${labels[i]}")
			kept_states+=("${states[i]}")
		done
		keys=("${kept_keys[@]}") labels=("${kept_labels[@]}") states=("${kept_states[@]}")
	fi
	if [[ -n $desktop_script ]]; then
		# The desktop script knows what each of its steps changes, so it reports their states in one call.
		while IFS=$'\t' read -r name state; do
			desktop_state[$name]=$state
		done < <(cat -- "$state_dir/desktop" 2>/dev/null || true)
		for i in "${!desktop_keys[@]}"; do
			name=${desktop_keys[i]}
			# The two cleanups of what Ubuntu adds to a desktop are offered on Ubuntu alone, and the boot screen,
			# which Ubuntu and Fedora have already, on Debian alone.
			[[ $distro == ubuntu || ($name != updaters && $name != debloat) ]] || continue
			[[ $distro == debian || $name != boot ]] || continue
			# The Yaru look is Ubuntu's own, which the GNOME look keeps there: it is offered elsewhere, and with
			# dnf it is the one desktop item.
			[[ $distro != ubuntu || $name != yaru ]] || continue
			((! yaru_alone)) || [[ $name == yaru ]] || continue
			keys+=("$name")
			labels+=("${desktop_labels[i]}")
			states+=("${desktop_state[$name]:-unknown}")
		done
	fi
	if [[ $distro == ubuntu ]]; then
		keys+=(cleanup)
		labels+=('Ubuntu cleanup: remove Snaps and all Snap data')
		if command -v snap >/dev/null; then states+=('Snap present'); else states+=('Snap not present'); fi
	fi
	rm -rf -- "$state_dir"
	# One part lists only its own items.
	if [[ $part != all ]]; then
		local part_keys=() part_labels=() part_states=()
		for i in "${!keys[@]}"; do
			in_part "${keys[i]}" || continue
			part_keys+=("${keys[i]}")
			part_labels+=("${labels[i]}")
			part_states+=("${states[i]}")
		done
		keys=("${part_keys[@]}") labels=("${part_labels[@]}") states=("${part_states[@]}")
	fi
	# One row an item, for the menu and for the printed list. Items that remove parts of the system start
	# unchecked, except in a full desktop install, which is every item but the Yaru look: a matter of taste, it
	# starts unchecked in every scope, so only a tick in the Partial list takes it. A full install with
	# nobody to ask never does.
	local menu_rows=() menu_picked=() menu_cursor=0 removals=0
	[[ $environment != desktop || $scope != full ]] || removals=1
	for i in "${!keys[@]}"; do
		printf -v 'menu_rows[i]' '%-47s %s%s%s' "${labels[i]}" "$GREY" "${states[i]}" "$RESET"
		case ${keys[i]} in
		software-next | gnome | updaters | debloat | cleanup) menu_picked[i]=$removals ;;
		yaru) menu_picked[i]=0 ;;
		*) menu_picked[i]=1 ;;
		esac
	done
	open_terminal || interactive=0
	# Git setup asks on the terminal, so it starts checked only when something is missing and someone can answer.
	if ((! interactive || git_ready)); then
		for i in "${!keys[@]}"; do
			[[ ${keys[i]} != git ]] || menu_picked[i]=0
		done
	fi
	# LINUX_TOOLBOX_ITEMS names the items itself, and nobody is asked. A name that is no item of this run is a
	# mistake to hear about, not to pass over: a mistyped one would leave its item out without a word.
	if [[ -n ${LINUX_TOOLBOX_ITEMS:-} ]]; then
		local item items
		read -r -a items <<<"$LINUX_TOOLBOX_ITEMS"
		for item in "${items[@]}"; do
			[[ " ${keys[*]} " == *" $item "* ]] ||
				fail "LINUX_TOOLBOX_ITEMS names $item, which is no item of this run: it has ${keys[*]}."
		done
		for i in "${!keys[@]}"; do
			menu_picked[i]=0
			[[ " ${items[*]} " != *" ${keys[i]} "* ]] || menu_picked[i]=1
		done
		interactive=0
	fi

	if ((interactive)) && [[ $scope == partial ]]; then
		menu many 'Components to install or update' 'Up/Down move, Space or number toggles, Enter installs'
	else
		# A full install, and a run with nobody to ask, take the items as ticked above.
		printf '\n %s[?]%s Components to install or update:\n' "$YELLOW" "$RESET"
		for i in "${!keys[@]}"; do
			printf '     %s %2d) %s\n' "$( ((menu_picked[i])) && echo '[x]' || echo '[ ]')" $((i + 1)) "${menu_rows[i]}"
		done
	fi
	# Without a terminal nothing is open, and closing it is no error.
	exec 3>&-
	components=
	for i in "${!keys[@]}"; do
		((menu_picked[i] == 0)) || components+="${keys[i]} "
	done
}

step_number=0
run_step() {
	step "$((++step_number))/$step_total $1"
}

# Run one step of the desktop script, as the user: GNOME settings are per user, and it uses sudo itself.
run_desktop_step() {
	local i
	# Already loaded when the menu asked it for the states.
	[[ -n $desktop_script ]] || desktop_script=$(load_script desktop/install-desktop.sh)
	for i in "${!desktop_keys[@]}"; do
		[[ ${desktop_keys[i]} == "$1" ]] || continue
		run_step "${desktop_titles[i]}"
		bash -c "$desktop_script" -- "$1" || fail "Unable to complete: ${desktop_titles[i]}."
		ok "${desktop_titles[i]} done"
	done
}

# Everything that acts is in main, which the last line calls: bash runs a script as it arrives, so a download
# cut off part-way would otherwise run the first half of the installer.
main() {
	case ${1:-} in
	'') ;;
	-h | --help)
		usage
		exit 0
		;;
	*)
		echo "Unknown option: $1" >&2
		usage >&2
		exit 2
		;;
	esac

	# The colours, status lines and checks, for this script and for each one it runs.
	lib=$(toolbox_file common/lib.sh) || {
		echo "This install.sh is a checkout's: it needs the toolbox's other files beside it." >&2
		echo "To install without a checkout, run: curl -fsSL https://setup.engmariz.com | bash" >&2
		exit 1
	}
	# shellcheck source=common/lib.sh
	source <(printf '%s\n' "$lib")
	require_user

	banner "Linux Toolbox Installer"

	step "Preflight checks"
	[[ $(uname -s) == Linux ]] || fail "This installer supports Linux only."
	require_arch
	ok "$(uname -m) is supported"
	require_distro
	ok "$distro_name ($pkg_manager) is supported"
	# One part runs with nobody to ask. The user part uses no sudo, and the system and image parts as root need
	# none.
	if [[ $part != all ]]; then
		export LINUX_TOOLBOX_NONINTERACTIVE=1
		ok "Part of the setup: $part"
	fi
	if [[ $part != user ]] && ((EUID != 0)); then
		command -v sudo >/dev/null || fail "sudo is required."
		sudo -v || fail "Unable to authenticate with sudo."
	fi

	# An OS installer's environment leaves /usr/local/bin, where the toolbox puts its programs, off PATH.
	[[ :$PATH: == *:/usr/local/bin:* ]] || PATH=/usr/local/bin:$PATH
	# Detect tools from earlier runs that are not on the default PATH yet.
	export PATH="${NVM_DIR:-$HOME/.nvm}/versions/node/current/bin:$HOME/.local/bin:$PATH"
	choose_environment
	choose_scope
	choose_components
	agents=()
	for agent in claude codex; do
		! selected "$agent" || agents+=("$agent")
	done
	step_total=0
	for component in packages go node shell prompt release "${desktop_keys[@]}"; do
		! selected "$component" || ((++step_total))
	done
	((${#agents[@]} == 0)) || ((++step_total))
	! selected aisetup || ((++step_total))
	# sudo resets the environment, so pass the prompt mode and any proxy settings on explicitly.
	mapfile -t root_env < <(proxy_env)
	as_root=(sudo env "LINUX_TOOLBOX_NONINTERACTIVE=${LINUX_TOOLBOX_NONINTERACTIVE:-0}" "${root_env[@]}" bash)
	commands=()

	# The Ubuntu cleanup comes first: nothing below then upgrades what it removes, or installs beside it. It
	# deletes every Snap's data. The Firefox item copies the Snap profile before that; without it, ask.
	if selected cleanup && [[ -d $HOME/snap/firefox/common/.mozilla/firefox && ! -d $HOME/.mozilla/firefox ]]; then
		if selected firefox; then
			[[ -n $desktop_script ]] || desktop_script=$(load_script desktop/install-desktop.sh)
			step "Firefox profile"
			bash -c "$desktop_script" -- --snap-profile || fail "Unable to copy Firefox's Snap profile."
		elif ! confirm "The cleanup deletes Firefox's Snap profile (bookmarks, passwords) in ~/snap/firefox. Delete it?"; then
			notice "Ubuntu cleanup skipped. Tick Firefox in the desktop items to copy the profile, or back it up."
			components=${components/cleanup/}
		fi
	fi
	if selected cleanup; then
		step "Ubuntu cleanup"
		# The steps below download with curl, and the cleanup removes one that is a Snap.
		if [[ $(command -v curl || true) == /snap/* ]]; then
			info "Installing the distribution's curl in place of the Snap..."
			sudo env "${root_env[@]}" apt-get -o DPkg::Lock::Timeout=300 install -y -qq curl >/dev/null ||
				fail "Unable to install curl."
		fi
		load_script server/ubuntu-cleanup.sh | sudo bash
		hash -r
		ok "Ubuntu cleanup complete"
	fi

	# Then every apt repository and its key, and one update of apt's lists for all the steps below, which the
	# system upgrade starts with. LINUX_TOOLBOX_APT_FRESH=1 tells each step that the lists have its repository.
	if [[ $pkg_manager == apt ]] && system_part; then
		desktop_sources=()
		for component in firefox vscode claude-desktop chatgpt; do
			! selected "$component" || desktop_sources+=("$component")
		done
		if selected packages || selected claude || ((${#desktop_sources[@]})); then
			step "Package repositories"
			if selected packages; then
				load_script common/install-dependencies.sh | "${as_root[@]}" -s -- --sources
			fi
			if selected claude; then
				[[ -n $ai_tools_script ]] || ai_tools_script=$(load_script common/install-ai-tools.sh)
				bash -c "$ai_tools_script" -- --sources claude </dev/null ||
					fail "Unable to add the Claude Code repository."
			fi
			if ((${#desktop_sources[@]})); then
				[[ -n $desktop_script ]] || desktop_script=$(load_script desktop/install-desktop.sh)
				bash -c "$desktop_script" -- --sources "${desktop_sources[@]}" ||
					fail "Unable to add the desktop apps' repositories."
				# The apps' catalogues, so that Software lists them. Piped, where the other scripts are an
				# argument of bash: with the apps' icons inside, this one is longer than an argument may be.
				load_script desktop/app-catalogs.sh | bash -s -- "${desktop_sources[@]}" ||
					fail "Unable to write the desktop apps' catalogues."
			fi
			if ! selected upgrade; then
				info "Updating package lists..."
				apt_update sudo env LC_ALL=C "${root_env[@]}"
			fi
			ok "Package repositories added"
		fi
		# So the installs below start from current packages.
		! selected upgrade || run_desktop_step upgrade
		if selected upgrade || selected packages || selected claude || ((${#desktop_sources[@]})); then
			export LINUX_TOOLBOX_APT_FRESH=1
			as_root=(sudo env LINUX_TOOLBOX_APT_FRESH=1 "${as_root[@]:2}")
		fi
	fi

	if selected packages; then
		run_step "System dependencies"
		load_script common/install-dependencies.sh | "${as_root[@]}"
		ok "System dependencies installed"
		commands+=(git gh make)
	fi

	if selected go; then
		run_step "Go"
		! system_part || load_script common/install-go.sh | "${as_root[@]}"
		go_path=$(command -v go || true)
		# The root step cannot see a Go on the user's PATH.
		[[ -z $go_path || $(readlink -f "$go_path") == /usr/local/go/* ]] ||
			notice "go on your PATH is $go_path, not /usr/local/bin/go."
		commands+=(go)
	fi
	if selected go && user_part; then
		# Built as the user into Go's tools folder (~/go/bin unless GOBIN or GOPATH says otherwise), where VS Code's Go extension looks for and updates
		# them too. gopls also serves Claude Code's gopls-lsp plugin; dlv, impl and goplay are the extension's own.
		go_tools=(
			golang.org/x/tools/gopls
			github.com/go-delve/delve/cmd/dlv
			github.com/josharian/impl
			github.com/haya14busa/goplay/cmd/goplay
			github.com/golangci/golangci-lint/v2/cmd/golangci-lint
			golang.org/x/tools/cmd/deadcode
			golang.org/x/tools/go/analysis/passes/modernize/cmd/modernize
			golang.org/x/vuln/cmd/govulncheck
		)
		for module in "${go_tools[@]}"; do
			if output=$(cd "$HOME" && go install "$module@latest" 2>&1 </dev/null); then
				ok "${module##*/} installed"
			else
				printf '%s\n' "$output" >&2
				notice "Could not install ${module##*/}; run: go install $module@latest"
			fi
		done
	fi

	if selected node; then
		run_step "Node.js"
		load_script common/install-node.sh | bash
		commands+=(node npm npx)
	fi

	if selected shell; then
		run_step "Shell tools"
		load_script common/install-shell-tools.sh | bash
		ok "Shell tools installed"
		commands+=(jq shellcheck shfmt rg actionlint)
	fi

	if selected prompt; then
		run_step "Starship prompt"
		load_script common/install-prompt.sh | bash
		ok "Starship prompt set up"
		commands+=(starship)
	fi

	release_ran=0
	if selected release; then
		run_step "GitHub release flow"
		# gh installs extensions with your GitHub sign-in, which a first login does not have yet.
		if [[ $part == user ]] && ! gh auth status >/dev/null 2>&1; then
			notice "Not signed in to GitHub yet: run install.sh again with Git setup and the release flow ticked."
		else
			load_script common/install-release-flow.sh | bash
			ok "GitHub release flow installed"
			release_ran=1
		fi
	fi

	# Before the AI steps: the VS Code item installs the Claude extension, which the AI setup then applies to.
	for component in "${desktop_keys[@]:1}"; do
		! selected "$component" || run_desktop_step "$component"
	done
	! selected firefox || commands+=(firefox)
	! selected vscode || commands+=(code)

	if ((${#agents[@]})) || selected aisetup; then
		# Already loaded when the menu asked it for the setup state.
		[[ -n $ai_tools_script ]] || ai_tools_script=$(load_script common/install-ai-tools.sh)
	fi

	if ((${#agents[@]})); then
		run_step "AI tools"
		if ! bash -c "$ai_tools_script" -- --cli "${agents[@]}" </dev/null; then
			fail "Unable to install AI tools."
		fi
		ok "AI tools installed"
		commands+=("${agents[@]}" bwrap socat)
	fi

	if selected aisetup; then
		run_step "AI setup"
		# For the agents installed above and those that were already there.
		setup_agents=()
		for agent in claude codex; do
			! agent_present "$agent" || setup_agents+=("$agent")
		done
		if ((${#setup_agents[@]} == 0)); then
			notice "No AI agent is installed; AI setup skipped."
		elif ! bash -c "$ai_tools_script" -- --setup "${setup_agents[@]}" </dev/null; then
			fail "Unable to set up the AI tools."
		else
			ok "AI skills, plugins, guidance and guardrails set up"
		fi
	fi

	# A gh Snap pointed Git's GitHub sign-in into /snap, which the cleanup removed at the start.
	if [[ $part == all ]] && selected cleanup && command -v gh >/dev/null &&
		[[ $(git config --global --get-regexp '^credential\..*helper$' 2>/dev/null) == *'!/snap/'* ]]; then
		gh auth setup-git --hostname github.com </dev/null ||
			notice "Run gh auth setup-git to repair Git's GitHub sign-in."
	fi

	step "Verifying installation"
	# Forget where commands were found: the steps may have removed an old copy in ~/.local/bin.
	hash -r
	for command in "${commands[@]}"; do
		command -v "$command" >/dev/null || fail "$command was not found after installation."
	done
	if ((release_ran)); then
		gh release-flow --help >/dev/null || fail "gh-release-flow was not found after installation."
	fi
	ok "All installed commands are available"

	# Every run with your part: one file gives bash the folders of the tools above, nvm on first use, history and
	# the prompt. An image's part writes it for every user, with the prompt it goes with.
	if user_part || { image_part && selected prompt; }; then
		step "Shell setup"
		shell_env_script=$(load_script common/install-shell-env.sh)
		# The text the shell setup writes, not a script: no lib.sh in front of it.
		shell_env=$(toolbox_file common/shell-env.sh) || fail "Unable to read common/shell-env.sh."
		bash -c "$shell_env_script" -- "$shell_env" </dev/null || fail "Unable to set up the shell environment."
	fi

	if selected git; then
		git_setup=$(load_script common/setup-git.sh)
		step "Git identity"
		if bash -c "$git_setup" -- identity </dev/tty; then
			ok "Git identity configured"
		else
			notice "Git identity was not changed"
		fi
		step "GitHub authentication"
		if bash -c "$git_setup" -- github </dev/tty; then
			ok "GitHub authentication configured"
		else
			notice "GitHub authentication was not changed"
		fi
	else
		notice "Git and GitHub setup skipped"
	fi

	banner "Setup complete"
}

main "$@"
