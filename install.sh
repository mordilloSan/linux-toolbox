#!/usr/bin/env bash
set -euo pipefail

base_url=https://raw.githubusercontent.com/mordilloSan/linux-toolbox/main
script_dir=
ai_tools_script=
# Only a checkout runs its sibling scripts; a release copy (base_url rewritten) always runs its own release's.
if [[ $base_url == */main && -n ${BASH_SOURCE[0]:-} && -f ${BASH_SOURCE[0]} ]]; then
	script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
fi

usage() {
	cat <<'EOF'
Usage: bash install.sh [-h | --help]
   or: curl -fsSL https://setup.engmariz.com | bash

Shows what is installed, asks which components to install or update, then runs them.
Run it as your regular user; it uses sudo where it needs root.

The installer takes no options. These environment variables answer its questions:
  LINUX_TOOLBOX_NONINTERACTIVE=1            no menu and no questions: the suggested components,
                                            and anything you set up yourself is kept
  LINUX_TOOLBOX_ENVIRONMENT=server|desktop  the environment, without being asked
  LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE=1       leave the AI agents' guidance, permission rules and hooks alone
EOF
}

# Print one of the toolbox's files: the checkout's own, or else a download.
fetch_file() {
	local text
	if [[ -n $script_dir && -f $script_dir/$1 ]]; then
		cat -- "$script_dir/$1"
	else
		# Download in full first: bash would run the partial last line of a cut-off download.
		text=$("${fetch[@]}" "$base_url/$1") || return
		printf '%s\n' "$text"
	fi
}

readonly LINE=' ───────────────────────────────────────────────────────'

# Print a script with lib.sh in front of it, ready for bash to run.
load_script() {
	local text
	text=$(fetch_file "$1") || fail "Unable to download $1."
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

# The desktop items, in the order they run: apps before the dock pins them, Firefox before the Ubuntu cleanup.
desktop_keys=(upgrade firefox vscode claude-desktop gnome look debloat)
desktop_labels=('System upgrade: apt upgrade and autoremove' 'Firefox .deb from Mozilla, auto-updated'
	'VS Code .deb from Microsoft, auto-updated' 'Claude Desktop' 'GNOME upstream: session, dock, AppIndicator'
	'GNOME look: Adwaita, Yaru icons, dock pins' 'Desktop cleanup: telemetry, crash reports, Help')
desktop_titles=('System upgrade' Firefox 'VS Code' 'Claude Desktop' 'Upstream GNOME Shell' 'GNOME look'
	'Desktop cleanup')
desktop_script=

# Set environment to server or desktop. LINUX_TOOLBOX_ENVIRONMENT answers without asking. With no terminal,
# or LINUX_TOOLBOX_NONINTERACTIVE=1, it is server, as it was before the desktop items existed.
choose_environment() {
	local names=(server desktop) cursor=0 key rest i drawn='' frame labels
	labels=('Server   command-line tools' 'Desktop  the same, plus desktop apps and GNOME setup')
	case ${LINUX_TOOLBOX_ENVIRONMENT:-} in
	server | desktop) environment=$LINUX_TOOLBOX_ENVIRONMENT ;;
	'')
		if [[ ${LINUX_TOOLBOX_NONINTERACTIVE:-0} == 1 ]] || ! { exec 3<>/dev/tty; } 2>/dev/null; then
			environment=server
		else
			# A graphical session suggests a desktop. Over SSH there is none, so server comes first.
			[[ -z ${XDG_CURRENT_DESKTOP:-} ]] || cursor=1
			printf '\n %s[?]%s Environment\n' "$YELLOW" "$RESET" >&3
			printf '     %sUp/Down or 1/2 choose, Enter confirms%s\n' "$GREY" "$RESET" >&3
			printf '\033[?25l' >&3
			trap 'printf "\033[?25h" >&3' EXIT
			while :; do
				frame=''
				[[ -z $drawn ]] || frame+=$'\033[2A'
				drawn=1
				for i in 0 1; do
					frame+=$(printf '\r\033[K   %s %d) %s' \
						"$( ((i == cursor)) && printf '%s>%s' "$GREEN" "$RESET" || echo ' ')" $((i + 1)) \
						"$( ((i == cursor)) && printf '%s%s%s' "$BOLD" "${labels[i]}" "$RESET" || echo "${labels[i]}")")$'\n'
				done
				printf '%s' "$frame" >&3
				IFS= read -rsn1 key <&3 || key=
				case $key in
				'') break ;;
				1 | 2) cursor=$((key - 1)) ;;
				$'\033')
					IFS= read -rsn2 -t 0.1 rest <&3 || rest=
					[[ $rest != '['[0-9] ]] || while IFS= read -rsn1 -t 0.1 key <&3 && [[ $key != [~A-Za-z] ]]; do :; done
					case $rest in
					'[A' | OA | '[B' | OB) cursor=$((1 - cursor)) ;;
					esac
					;;
				esac
			done
			printf '\033[?25h' >&3
			trap - EXIT
			exec 3>&-
			environment=${names[cursor]}
		fi
		;;
	*) fail "LINUX_TOOLBOX_ENVIRONMENT is '$LINUX_TOOLBOX_ENVIRONMENT'; use server or desktop." ;;
	esac
	if [[ $environment == desktop ]] && ! command -v apt-get >/dev/null; then
		notice "The desktop items need apt; showing the server items only."
		environment=server
	fi
	ok "Environment: $environment"
}

# Succeeds when the agent is installed. Claude Code also comes inside the VS Code extension and Claude Desktop,
# which read the same ~/.claude, so the AI setup applies to them even without the CLI.
agent_present() {
	local path
	! command -v "$1" >/dev/null || return 0
	[[ $1 == claude ]] || return 1
	for path in "$HOME"/.vscode/extensions/anthropic.claude-code-*/resources/native-binary/claude \
		"$HOME"/.config/Claude/claude-code/*/*/claude; do
		[[ ! -x $path ]] || return 0
	done
	return 1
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

# Show every component with its detected state, then read the selection.
choose_components() {
	local keys labels states i agent ai_agents=() git_state='' git_ready=0 interactive=1 state_dir
	keys=(packages go node shell prompt release claude codex aisetup git)
	labels=('System packages: git, gh, make, tar' Go 'Node.js LTS through nvm'
		'Shell tools: jq, ShellCheck, rg, shfmt' 'Prompt: Starship and history in bash' 'GitHub release flow'
		'Claude Code' 'Codex CLI'
		'AI setup: skills, plugins, guidance, guardrails' 'Git identity and GitHub sign-in')
	step "Checking what is installed"
	# The scripts that report states are loaded first, one after the other, so a piped install downloads them in a
	# fixed order. Every check then runs at once, each into its own file, and the menu waits for the slowest.
	for agent in claude codex; do
		! agent_present "$agent" || ai_agents+=("$agent")
	done
	if ((${#ai_agents[@]})); then
		ai_tools_script=$(load_script install-ai-tools.sh 2>/dev/null) || ai_tools_script=
	fi
	[[ $environment != desktop ]] || desktop_script=$(load_script install-desktop.sh 2>/dev/null) || desktop_script=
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
	if [[ $environment == desktop ]]; then
		# The desktop script knows what each of its steps changes, so it reports their states in one call.
		local -A desktop_state=()
		local name state kept_keys=() kept_labels=() kept_states=()
		# A desktop gets no AI agents from the installer: it leaves the Claude Code and Codex CLI items out.
		for i in "${!keys[@]}"; do
			[[ ${keys[i]} != claude && ${keys[i]} != codex ]] || continue
			kept_keys+=("${keys[i]}")
			kept_labels+=("${labels[i]}")
			kept_states+=("${states[i]}")
		done
		keys=("${kept_keys[@]}") labels=("${kept_labels[@]}") states=("${kept_states[@]}")
		while IFS=$'\t' read -r name state; do
			desktop_state[$name]=$state
		done < <(cat -- "$state_dir/desktop" 2>/dev/null || true)
		keys+=("${desktop_keys[@]}")
		labels+=("${desktop_labels[@]}")
		for name in "${desktop_keys[@]}"; do
			states+=("${desktop_state[$name]:-unknown}")
		done
	fi
	if grep -Eq '^ID="?ubuntu"?$' /etc/os-release 2>/dev/null; then
		keys+=(cleanup)
		labels+=('Ubuntu cleanup: remove Snaps and all Snap data')
		if command -v snap >/dev/null; then states+=('Snap present'); else states+=('Snap not present'); fi
	fi
	rm -rf -- "$state_dir"
	local picked=()
	# Items that remove parts of the system start unchecked.
	for i in "${!keys[@]}"; do
		case ${keys[i]} in
		gnome | debloat | cleanup) picked[i]=0 ;;
		*) picked[i]=1 ;;
		esac
	done
	if [[ ${LINUX_TOOLBOX_NONINTERACTIVE:-0} == 1 ]] || ! { exec 3<>/dev/tty; } 2>/dev/null; then
		interactive=0
	fi
	# Git setup asks on the terminal, so it starts checked only when something is missing and someone can answer.
	if ((! interactive || git_ready)); then
		for i in "${!keys[@]}"; do
			[[ ${keys[i]} != git ]] || picked[i]=0
		done
	fi

	if ((! interactive)); then
		printf '\n %s[?]%s Components to install or update:\n' "$YELLOW" "$RESET"
		for i in "${!keys[@]}"; do
			printf '     %s %2d) %-47s %s%s%s\n' "$( ((picked[i])) && echo '[x]' || echo '[ ]')" \
				$((i + 1)) "${labels[i]}" "$GREY" "${states[i]}" "$RESET"
		done
	else
		pick_components
	fi
	components=
	for i in "${!keys[@]}"; do
		((picked[i] == 0)) || components+="${keys[i]} "
	done
}

# Arrow-key checklist on fd 3. Uses the caller's keys, labels, states and picked.
pick_components() {
	local count=${#keys[@]} cursor=0 key rest i drawn='' frame
	printf '\n %s[?]%s Components to install or update\n' "$YELLOW" "$RESET" >&3
	printf '     %sUp/Down move, Space or number toggles, Enter installs%s\n' "$GREY" "$RESET" >&3
	# Hide the terminal cursor while the list redraws; restore it on exit or Ctrl+C.
	printf '\033[?25l' >&3
	trap 'printf "\033[?25h" >&3' EXIT
	while :; do
		# Build the whole frame first and write it once, so the terminal never shows a half-drawn list.
		# Redraw in place after the first pass. No line wrap: a wrapped row would make the cursor-up miss.
		frame=''
		[[ -z $drawn ]] || frame+=$(printf '\033[%dA' "$count")
		drawn=1
		frame+=$'\033[?7l'
		for i in "${!keys[@]}"; do
			frame+=$(printf '\r\033[K   %s %s %2d) %-47s %s%s%s\n' \
				"$( ((i == cursor)) && printf '%s>%s' "$GREEN" "$RESET" || echo ' ')" \
				"$( ((picked[i])) && printf '%s[x]%s' "$GREEN" "$RESET" || echo '[ ]')" \
				$((i + 1)) "${labels[i]}" "$GREY" "${states[i]}" "$RESET")$'\n'
		done
		frame+=$'\033[?7h'
		printf '%s' "$frame" >&3
		IFS= read -rsn1 key <&3 || key=
		case $key in
		'') break ;;
		' ') picked[cursor]=$((! picked[cursor])) ;;
		[0-9])
			# 0 is the tenth item.
			((key)) || key=10
			if ((key <= count)); then
				cursor=$((key - 1))
				picked[cursor]=$((! picked[cursor]))
			fi
			;;
		$'\033')
			IFS= read -rsn2 -t 0.1 rest <&3 || rest=
			# Drop the rest of longer keys (F5 is ESC [15~, Shift+Down is ESC [1;2B) so its digits do not toggle items.
			[[ $rest != '['[0-9] ]] || while IFS= read -rsn1 -t 0.1 key <&3 && [[ $key != [~A-Za-z] ]]; do :; done
			case $rest in
			'[A' | OA) cursor=$(((cursor + count - 1) % count)) ;;
			'[B' | OB) cursor=$(((cursor + 1) % count)) ;;
			esac
			;;
		esac
	done
	printf '\033[?25h' >&3
	trap - EXIT
	exec 3>&-
}

step_number=0
run_step() {
	step "$((++step_number))/$step_total $1"
}

# Run one step of the desktop script, as the user: GNOME settings are per user, and it uses sudo itself.
run_desktop_step() {
	local i
	# Already loaded when the menu asked it for the states.
	[[ -n $desktop_script ]] || desktop_script=$(load_script install-desktop.sh)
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

	if command -v curl >/dev/null; then
		# HTTPS only, redirects included, and give up after a minute with no data instead of hanging.
		fetch=(curl -fsSL --proto '=https' --tlsv1.2 --speed-limit 1 --speed-time 60)
	elif command -v wget >/dev/null; then
		fetch=(wget --https-only -qO-)
	else
		echo "curl or wget is required." >&2
		exit 1
	fi

	# The colours, status lines and checks, for this script and for each one it runs.
	lib=$(fetch_file lib.sh) || {
		echo "Unable to download lib.sh." >&2
		exit 1
	}
	# shellcheck source=lib.sh
	source <(printf '%s\n' "$lib")
	require_user

	banner "Linux Toolbox Installer"

	step "Preflight checks"
	[[ $(uname -s) == Linux ]] || fail "This installer supports Linux only."
	case $(uname -m) in
	x86_64 | amd64 | aarch64 | arm64) ;;
	*) fail "Unsupported architecture: $(uname -m)" ;;
	esac
	command -v sudo >/dev/null || fail "sudo is required."
	sudo -v || fail "Unable to authenticate with sudo."
	ok "Linux $(uname -m) is supported"

	# Detect tools from earlier runs that are not on the default PATH yet.
	export PATH="${NVM_DIR:-$HOME/.nvm}/versions/node/current/bin:$HOME/.local/bin:$PATH"
	choose_environment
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
	root_env=("LINUX_TOOLBOX_NONINTERACTIVE=${LINUX_TOOLBOX_NONINTERACTIVE:-0}")
	for var in http_proxy https_proxy no_proxy HTTP_PROXY HTTPS_PROXY NO_PROXY; do
		[[ -z ${!var:-} ]] || root_env+=("$var=${!var}")
	done
	as_root=(sudo env "${root_env[@]}" bash)
	commands=()

	# First, so the installs below start from current packages.
	! selected upgrade || run_desktop_step upgrade

	if selected packages; then
		run_step "System dependencies"
		load_script install-dependencies.sh | "${as_root[@]}"
		ok "System dependencies installed"
		commands+=(git gh make)
	fi

	if selected go; then
		run_step "Go"
		load_script install-go.sh | "${as_root[@]}"
		go_path=$(command -v go || true)
		# The root step cannot see a Go on the user's PATH.
		[[ -z $go_path || $(readlink -f "$go_path") == /usr/local/go/* ]] ||
			notice "go on your PATH is $go_path, not /usr/local/bin/go."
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
		commands+=(go)
	fi

	if selected node; then
		run_step "Node.js"
		load_script install-node.sh | bash
		commands+=(node npm npx)
	fi

	if selected shell; then
		run_step "Shell tools"
		load_script install-shell-tools.sh | bash
		ok "Shell tools installed"
		commands+=(jq shellcheck shfmt rg actionlint)
	fi

	if selected prompt; then
		run_step "Starship prompt"
		load_script install-prompt.sh | bash
		ok "Starship prompt set up"
		commands+=(starship)
	fi

	if selected release; then
		run_step "GitHub release flow"
		load_script install-release-flow.sh | bash
		ok "GitHub release flow installed"
	fi

	# Before the AI steps: the VS Code item installs the Claude extension, which the AI setup then applies to.
	for component in "${desktop_keys[@]:1}"; do
		! selected "$component" || run_desktop_step "$component"
	done
	! selected firefox || commands+=(firefox)
	! selected vscode || commands+=(code)

	if ((${#agents[@]})) || selected aisetup; then
		# Already loaded when the menu asked it for the setup state.
		[[ -n $ai_tools_script ]] || ai_tools_script=$(load_script install-ai-tools.sh)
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

	# The cleanup deletes every Snap's data. The Firefox item above copies the Snap profile; without it, ask.
	if selected cleanup && [[ -d $HOME/snap/firefox/common/.mozilla/firefox && ! -d $HOME/.mozilla/firefox ]] &&
		! confirm "The cleanup deletes Firefox's Snap profile (bookmarks, passwords) in ~/snap/firefox. Delete it?"; then
		notice "Ubuntu cleanup skipped. Tick Firefox in the desktop items to copy the profile, or back it up."
		components=${components/cleanup/}
	fi

	# Before the check, so a kept Snap tool that the cleanup removes is reported missing.
	if selected cleanup; then
		step "Ubuntu cleanup"
		load_script ubuntu-cleanup.sh | sudo bash
		ok "Ubuntu cleanup complete"
		# A gh Snap pointed Git's GitHub sign-in into /snap, which the cleanup just removed.
		if [[ $(git config --global --get-regexp '^credential\..*helper$' 2>/dev/null) == *'!/snap/'* ]] &&
			command -v gh >/dev/null; then
			gh auth setup-git --hostname github.com </dev/null ||
				notice "Run gh auth setup-git to repair Git's GitHub sign-in."
		fi
	fi

	step "Verifying installation"
	for command in "${commands[@]}"; do
		command -v "$command" >/dev/null || fail "$command was not found after installation."
	done
	if selected release; then
		gh release-flow --help >/dev/null || fail "gh-release-flow was not found after installation."
	fi
	ok "All installed commands are available"

	# Every run: one file gives bash the folders of the tools above, nvm on first use, history and the prompt.
	step "Shell setup"
	shell_env_script=$(load_script install-shell-env.sh)
	# The text the shell setup writes, not a script: no lib.sh in front of it.
	shell_env=$(fetch_file shell-env.sh) || fail "Unable to download shell-env.sh."
	bash -c "$shell_env_script" -- "$shell_env" </dev/null || fail "Unable to set up the shell environment."

	if selected git; then
		git_setup=$(load_script setup-git.sh)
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
