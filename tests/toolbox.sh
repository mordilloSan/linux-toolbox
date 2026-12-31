# shellcheck shell=bash
# Linux Toolbox: the toolbox's tests. tests/run reads this file and runs its tests; test_dir, pass and the tags
# are its own.
: "${test_dir:?run these with: bash tests/run}"

test_installer_orchestration() {
	local root="$test_dir/orchestration" output script run
	mkdir -p "$root/bin" "$root/home/.local/bin" "$root/checkout/common" "$root/checkout/desktop" "$root/checkout/server"
	cat >"$root/bin/mock" <<'EOF'
#!/usr/bin/env bash
case ${0##*/} in
# The installer downloads no part of the toolbox, so its own run calls neither.
curl | wget) echo "$*" >>"$MOCK_DOWNLOADS" ;;
# A cleared environment, like real sudo. MOCK_LOG is the test's own, for the stubs that run as root.
sudo) [[ ${1:-} == -v ]] || exec env -i PATH="$PATH" MOCK_LOG="$MOCK_LOG" LINUX_TOOLBOX_APT_DIR="$LINUX_TOOLBOX_APT_DIR" "$@" ;;
go) [[ " $* " != *" ${MOCK_GO_FAIL:-none}@latest "* ]] || exit 1 ;;
esac
EOF
	chmod +x "$root/bin/mock"
	for command in curl wget sudo git gh jq make go node npm npx codex claude shellcheck shfmt rg actionlint starship bwrap socat \
		apt-get dpkg firefox code; do
		ln -s mock "$root/bin/$command"
	done
	# Every run starts in a folder with nothing of the toolbox in it, as a release's install.sh arrives.
	run=(env -C "$root/home" "PATH=$root/bin:$PATH" "HOME=$root/home" "MOCK_DOWNLOADS=$root/downloads")

	# A checkout with the real install.sh and lib.sh, which the installer reads itself, and a stub for every
	# other file. Each stub logs its name and the prompt mode it got.
	cp install.sh "$root/checkout/"
	cp common/lib.sh common/bundle "$root/checkout/common/"
	for script in common/*.sh desktop/*.sh server/*.sh; do
		[[ $script != common/lib.sh ]] || continue
		# shellcheck disable=SC2016
		printf '#!/usr/bin/env bash\necho "%s ${LINUX_TOOLBOX_NONINTERACTIVE:-unset}" >>"$MOCK_LOG"\n' "$script" \
			>"$root/checkout/$script"
	done
	# A release's install.sh, made from that checkout: the same stubs, inside it.
	bash "$root/checkout/common/bundle" >"$root/install.sh"
	# The scripts in the order they run. The AI script runs first for the menu's state. Then the two scripts with
	# an apt repository run for it alone, before the one update of apt's lists. Then each step, the AI script for
	# the agents and for their setup. The shell setup runs last; shell-env.sh is the text it writes, not a script
	# that runs.
	printf 'common/%s 1\n' install-ai-tools.sh install-dependencies.sh install-ai-tools.sh \
		install-dependencies.sh install-go.sh install-node.sh \
		install-shell-tools.sh install-prompt.sh install-release-flow.sh install-ai-tools.sh install-ai-tools.sh \
		install-shell-env.sh >"$root/expected"

	output=$("${run[@]}" MOCK_LOG="$root/piped" MOCK_GO_FAIL=github.com/josharian/impl \
		LINUX_TOOLBOX_NONINTERACTIVE=1 bash <"$root/install.sh" 2>&1)
	grep -Fq 'Setup complete' <<<"$output"
	# The preflight reports the processor and the distribution, each on its own line.
	grep -Eq ' [a-z0-9_]+ is supported$' <<<"$output"
	grep -Eq ' Ubuntu 26\.10 \(apt\) is supported$' <<<"$output"
	# Without a terminal the Git item starts unchecked, since its setup asks questions.
	grep -Eq '\[ \] 10\) Git identity and GitHub sign-in .*no identity, signed in to GitHub' <<<"$output"
	# The stub prints no setup state, so the AI setup item shows it as unknown.
	grep -Eq '\[x\]  9\) AI setup: skills, plugins, guidance, guardrails .*unknown' <<<"$output"
	grep -Fq 'AI skills, plugins, guidance and guardrails set up' <<<"$output"
	grep -Fq 'Git and GitHub setup skipped' <<<"$output"
	# A Go tool that fails to build is reported, and the others still install.
	for tool in gopls dlv goplay golangci-lint deadcode modernize govulncheck; do
		grep -Fq " $tool installed" <<<"$output"
	done
	[[ $output != *' impl installed'* ]]
	grep -Fq 'Could not install impl; run: go install github.com/josharian/impl@latest' <<<"$output"
	# Every step got the prompt mode, the root ones too: the fake sudo clears the environment like real sudo.
	diff -u "$root/expected" "$root/piped"

	# The system part runs the system halves alone: no Node, release flow, AI agents or setup, or shell setup.
	output=$("${run[@]}" MOCK_LOG="$root/system" LINUX_TOOLBOX_PART=system bash <"$root/install.sh" 2>&1)
	grep -Fq 'Part of the setup: system' <<<"$output"
	[[ $output != *' gopls installed'* ]]
	diff -u <(printf 'common/%s 1\n' install-ai-tools.sh install-dependencies.sh install-dependencies.sh install-go.sh \
		install-shell-tools.sh install-prompt.sh) "$root/system"
	# The user part runs the rest, with no sudo: the Go tools without Go itself, the prompt's settings, and the
	# release flow while gh is signed in.
	output=$("${run[@]}" MOCK_LOG="$root/user" LINUX_TOOLBOX_PART=user bash <"$root/install.sh" 2>&1)
	grep -Fq 'Part of the setup: user' <<<"$output"
	grep -Fq ' gopls installed' <<<"$output"
	diff -u <(printf 'common/%s 1\n' install-ai-tools.sh install-node.sh install-prompt.sh install-release-flow.sh \
		install-ai-tools.sh install-shell-env.sh) "$root/user"
	[[ $output != *'sudo'* ]]
	# An image's part runs the system halves and, in place of the user part, the shell setup for every user. It
	# takes the items its list names and no other: here no Go. An item that belongs to one account is none of its.
	output=$("${run[@]}" MOCK_LOG="$root/image" LINUX_TOOLBOX_PART=image LINUX_TOOLBOX_IMAGE_ROOT="$root/image-root" \
		LINUX_TOOLBOX_ITEMS='packages shell prompt' bash <"$root/install.sh" 2>&1)
	grep -Fq 'Part of the setup: image' <<<"$output"
	grep -Eq '\[ \]  2\) Go ' <<<"$output"
	grep -Eq '\[x\]  4\) Prompt: Starship and history in bash' <<<"$output"
	diff -u <(printf 'common/%s 1\n' install-ai-tools.sh install-dependencies.sh install-dependencies.sh install-shell-tools.sh \
		install-prompt.sh install-shell-env.sh) "$root/image"
	if output=$("${run[@]}" MOCK_LOG="$root/image" LINUX_TOOLBOX_PART=image LINUX_TOOLBOX_IMAGE_ROOT="$root/image-root" \
		LINUX_TOOLBOX_ITEMS='packages node' bash <"$root/install.sh" 2>&1); then
		return 1
	fi
	grep -Fq 'LINUX_TOOLBOX_ITEMS names node, which is no item of this run: it has packages go shell prompt' <<<"$output"

	# On a terminal, Enter takes the suggested environment (server, with no graphical session) and then a full
	# install: the items as listed, with no list to tick. With no Git identity the Git item starts checked and
	# runs both Git steps.
	output=$(printf '\n\n' | "${run[@]}" MOCK_LOG="$root/interactive" \
		timeout 20 script -qfec "bash <'$root/install.sh'" /dev/null)
	grep -Fq 'Server install' <<<"$output"
	grep -Eq '\[x\] 10\) Git identity and GitHub sign-in' <<<"$output"
	[[ $output != *'Space or number toggles'* ]]
	grep -Fq 'Environment: server' <<<"$output"
	grep -Fq 'Git identity configured' <<<"$output"
	grep -Fq 'GitHub authentication configured' <<<"$output"
	diff -u <(cut -d' ' -f1 "$root/expected" && printf 'common/setup-git.sh\n%.0s' 1 2) <(cut -d' ' -f1 "$root/interactive")

	# A partial install (2, then Enter) shows the list to tick: Space unticks the first item, the system packages.
	output=$(printf '\n2\n \n' | "${run[@]}" MOCK_LOG="$root/partial" \
		timeout 20 script -qfec "bash <'$root/install.sh'" /dev/null)
	grep -Fq 'Space or number toggles' <<<"$output"
	[[ $output != *'System dependencies installed'* ]]
	grep -Fq 'Shell tools installed' <<<"$output"
	diff -u <(cut -d' ' -f1 "$root/expected" | grep -vx common/install-dependencies.sh &&
		printf 'common/setup-git.sh\n%.0s' 1 2) <(cut -d' ' -f1 "$root/partial")

	# A checkout's install.sh runs the files beside it.
	"${run[@]}" MOCK_LOG="$root/local" LINUX_TOOLBOX_NONINTERACTIVE=1 bash "$root/checkout/install.sh" >/dev/null
	diff -u "$root/expected" "$root/local"
	# A release's install.sh runs the files inside it, whatever sits beside it.
	mkdir -p "$root/saved/common"
	cp "$root/install.sh" "$root/saved/"
	echo 'exit 1' >"$root/saved/common/lib.sh"
	"${run[@]}" MOCK_LOG="$root/inside" LINUX_TOOLBOX_NONINTERACTIVE=1 bash "$root/saved/install.sh" >/dev/null
	diff -u "$root/expected" "$root/inside"
	# A checkout's install.sh without its files, piped or saved alone, runs nothing and says where the installer is.
	cp install.sh "$root/home/"
	for script in 'bash <install.sh' 'bash install.sh'; do
		if output=$("${run[@]}" MOCK_LOG="$root/alone" LINUX_TOOLBOX_NONINTERACTIVE=1 bash -c "$script" 2>&1); then
			return 1
		fi
		[[ $output == *$'files beside it.\nTo install without a checkout, run: curl -fsSL https://setup.engmariz.com | bash' ]]
	done
	[[ ! -e $root/alone ]]
	# A checkout that lacks a script stops with a FAILED line, before any later step.
	rm "$root/checkout/common/install-node.sh"
	if output=$("${run[@]}" MOCK_LOG="$root/lacking" LINUX_TOOLBOX_NONINTERACTIVE=1 \
		bash "$root/checkout/install.sh" 2>&1); then
		return 1
	fi
	grep -Fq 'Unable to read common/install-node.sh.' <<<"$output"
	[[ $(tail -n 1 "$root/lacking") == 'common/install-go.sh 1' ]]

	# The desktop adds its items after the server ones. The desktop script reports their states (the stub
	# reports none) and runs each desktop step.
	output=$("${run[@]}" MOCK_LOG="$root/desktop" LINUX_TOOLBOX_ENVIRONMENT=desktop \
		LINUX_TOOLBOX_NONINTERACTIVE=1 bash <"$root/install.sh" 2>&1)
	grep -Fq 'Environment: desktop' <<<"$output"
	# No AI agents on a desktop: their items are left out, and AI setup is item 7.
	[[ $output != *'Claude Code'* && $output != *'Codex CLI'* ]]
	grep -Eq '\[x\]  7\) AI setup' <<<"$output"
	grep -Eq '\[ \]  8\) Git identity and GitHub sign-in' <<<"$output"
	grep -Eq '\[x\]  9\) System upgrade: apt upgrade and autoremove .*unknown' <<<"$output"
	grep -Eq '\[x\] 10\) Firefox' <<<"$output"
	grep -Eq '\[x\] 13\) ChatGPT repository from OpenAI, no install' <<<"$output"
	# The items that remove parts of the system start unchecked.
	grep -Eq '\[x\] 14\) LibreOffice' <<<"$output"
	grep -Eq '\[ \] 15\) Software Next' <<<"$output"
	grep -Eq '\[x\] 17\) BudsLink' <<<"$output"
	grep -Eq '\[ \] 18\) GNOME upstream' <<<"$output"
	grep -Eq '\[x\] 19\) GNOME extensions' <<<"$output"
	grep -Eq '\[ \] 21\) Updater cleanup' <<<"$output"
	grep -Eq '\[ \] 22\) Desktop cleanup' <<<"$output"
	[[ $output != *'AI tools installed'* ]]
	# The Yaru look is Ubuntu's own already: no item for it here.
	[[ $output != *'Yaru look'* ]]
	# The upgrade is the first step; the GNOME look runs after the apps it pins to the dock.
	grep -Fq '1/17 System upgrade' <<<"$output"
	grep -Fq 'VS Code done' <<<"$output"
	[[ $(grep -o 'Claude Desktop done\|ChatGPT repository done\|GNOME look done' <<<"$output" | tr '\n' ' ') == 'Claude Desktop done ChatGPT repository done GNOME look done ' ]]
	[[ $output != *'Upstream GNOME Shell done'* ]]
	# The menu asks the AI script and the desktop script for their states at once, so those two come in either
	# order. Then the repositories of the system packages and of the desktop apps, the apps' catalogues, the
	# upgrade, the server steps,
	# the nine other desktop steps, and the AI setup alone.
	diff -u <(printf '%s 1\n' common/install-ai-tools.sh desktop/install-desktop.sh) <(head -n 2 "$root/desktop" | sort)
	diff -u <(printf '%s 1\n' common/install-dependencies.sh desktop/install-desktop.sh desktop/app-catalogs.sh \
		desktop/install-desktop.sh &&
		sed -n 4,9p "$root/expected" &&
		printf 'desktop/install-desktop.sh 1\n%.0s' {1..9} &&
		printf 'common/%s 1\n' install-ai-tools.sh install-shell-env.sh) <(tail -n +3 "$root/desktop")

	# ChatGPT's item is a repository, as the three apps have: taken alone, it is still added before the one update
	# of apt's lists.
	output=$("${run[@]}" MOCK_LOG="$root/desktop-chatgpt" LINUX_TOOLBOX_ENVIRONMENT=desktop LINUX_TOOLBOX_ITEMS=chatgpt \
		LINUX_TOOLBOX_NONINTERACTIVE=1 bash <"$root/install.sh" 2>&1)
	grep -Fq 'Package repositories added' <<<"$output"
	grep -Fq 'ChatGPT repository done' <<<"$output"

	# On a terminal the desktop question starts on Partial. A full desktop install (1, then Enter) is every item:
	# the ones that remove parts of the system run too, the Ubuntu cleanup before everything else.
	output=$(printf '1\n' | "${run[@]}" MOCK_LOG="$root/desktop-full" LINUX_TOOLBOX_ENVIRONMENT=desktop \
		timeout 20 script -qfec "bash <'$root/install.sh'" /dev/null)
	grep -Fq 'Desktop install' <<<"$output"
	[[ $output != *'Space or number toggles'* ]]
	grep -Eq '\[x\] 15\) Software Next' <<<"$output"
	grep -Eq '\[x\] 18\) GNOME upstream' <<<"$output"
	grep -Eq '\[x\] 21\) Updater cleanup' <<<"$output"
	grep -Eq '\[x\] 22\) Desktop cleanup' <<<"$output"
	grep -Eq '\[x\] 23\) Ubuntu cleanup' <<<"$output"
	grep -Fq 'Software Next done' <<<"$output"
	grep -Fq 'Upstream GNOME Shell done' <<<"$output"
	grep -Fq 'Desktop cleanup done' <<<"$output"
	grep -Fq 'Ubuntu cleanup complete' <<<"$output"
	[[ $(sed -n 3p "$root/desktop-full") == server/ubuntu-cleanup.sh\ * ]]
	# Enter alone takes Partial, whose list starts with those items unchecked.
	output=$(printf '\n\n' | "${run[@]}" MOCK_LOG="$root/desktop-partial" LINUX_TOOLBOX_ENVIRONMENT=desktop \
		timeout 20 script -qfec "bash <'$root/install.sh'" /dev/null)
	grep -Fq 'Space or number toggles' <<<"$output"
	[[ $output != *'Upstream GNOME Shell done'* && $output != *'Ubuntu cleanup complete'* ]]
	[[ $(grep -c ubuntu-cleanup.sh "$root/desktop-partial" || true) == 0 ]]

	# On Debian the two cleanups of what Ubuntu adds are not on the list, nor is the Ubuntu cleanup.
	printf '%s\n' 'ID=debian' 'PRETTY_NAME="Debian GNU/Linux 13 (trixie)"' >"$root/os-release-debian"
	output=$("${run[@]}" MOCK_LOG="$root/desktop-debian" LINUX_TOOLBOX_ENVIRONMENT=desktop \
		LINUX_TOOLBOX_OS_RELEASE="$root/os-release-debian" LINUX_TOOLBOX_NONINTERACTIVE=1 bash <"$root/install.sh")
	grep -Eq '\[x\] 20\) GNOME look' <<<"$output"
	[[ $output != *'Updater cleanup'* && $output != *'Desktop cleanup'* && $output != *'Ubuntu cleanup'* ]]
	# There the Yaru look is an item, unchecked in every scope: a full install with nobody to
	# ask leaves it out.
	grep -Eq '\[ \] 21\) Yaru look' <<<"$output"
	output=$("${run[@]}" MOCK_LOG="$root/desktop-debian" LINUX_TOOLBOX_ENVIRONMENT=desktop LINUX_TOOLBOX_SCOPE=full \
		LINUX_TOOLBOX_OS_RELEASE="$root/os-release-debian" LINUX_TOOLBOX_NONINTERACTIVE=1 bash <"$root/install.sh")
	grep -Eq '\[x\] 18\) GNOME upstream' <<<"$output"
	grep -Eq '\[ \] 21\) Yaru look' <<<"$output"
	[[ $output != *'Yaru look done'* ]]
	# A tick in the Partial list takes it: Enter for Partial, up twice from the top to item 21, Space, Enter.
	output=$(printf '\nkk \n' | "${run[@]}" MOCK_LOG="$root/desktop-debian" LINUX_TOOLBOX_ENVIRONMENT=desktop \
		LINUX_TOOLBOX_OS_RELEASE="$root/os-release-debian" timeout 20 script -qfec "bash <'$root/install.sh'" /dev/null)
	grep -Fq 'Yaru look done' <<<"$output"
	# With dnf no other desktop item runs: Desktop there is the server list, AI agents and all, with the Yaru look.
	printf '%s\n' 'ID=fedora' 'PRETTY_NAME="Fedora Linux 43"' >"$root/os-release-fedora"
	ln -s mock "$root/bin/dnf"
	ln -s mock "$root/bin/rpm"
	output=$("${run[@]}" MOCK_LOG="$root/desktop-fedora" LINUX_TOOLBOX_ENVIRONMENT=desktop \
		LINUX_TOOLBOX_OS_RELEASE="$root/os-release-fedora" LINUX_TOOLBOX_NONINTERACTIVE=1 bash <"$root/install.sh" 2>&1)
	grep -Fq 'The desktop items need apt, all but the Yaru look; showing it with the server items.' <<<"$output"
	grep -Fq 'Environment: server' <<<"$output"
	grep -Eq '\[ \] 11\) Yaru look' <<<"$output"
	[[ $output == *'Claude Code'* && $output != *'GNOME look'* && $output != *'Yaru look done'* ]]
	rm "$root/bin/dnf" "$root/bin/rpm"

	# A misspelt environment stops before any step.
	if output=$("${run[@]}" MOCK_LOG="$root/stopped" LINUX_TOOLBOX_ENVIRONMENT=laptop \
		LINUX_TOOLBOX_NONINTERACTIVE=1 bash <"$root/install.sh" 2>&1); then
		return 1
	fi
	grep -Fq "LINUX_TOOLBOX_ENVIRONMENT is 'laptop'; use server or desktop." <<<"$output"

	# A distribution with neither apt nor dnf stops in the preflight.
	printf '%s\n' 'ID=arch' 'PRETTY_NAME="Arch Linux"' >"$root/arch-release"
	if output=$("${run[@]}" MOCK_LOG="$root/stopped" LINUX_TOOLBOX_OS_RELEASE="$root/arch-release" \
		LINUX_TOOLBOX_NONINTERACTIVE=1 bash <"$root/install.sh" 2>&1); then
		return 1
	fi
	grep -Fq 'Unsupported distribution: Arch Linux.' <<<"$output"
	grep -Fq 'open an issue at https://github.com/mordilloSan/linux-toolbox/issues' <<<"$output"
	[[ $output != *'Components to install'* ]]

	# --help prints the usage and any other option is refused.
	output=$("${run[@]}" MOCK_LOG="$root/stopped" bash -s -- --help <"$root/install.sh")
	grep -Fq 'Usage: bash install.sh' <<<"$output"
	if output=$("${run[@]}" MOCK_LOG="$root/stopped" bash -s -- --yes <"$root/install.sh" 2>&1); then
		return 1
	fi
	grep -Fq 'Unknown option: --yes' <<<"$output"
	# A download cut off part-way runs nothing: inside main, inside one of the files that follow it, or just
	# before the last line, which calls main.
	# shellcheck disable=SC2016
	for script in '/banner "Setup complete"/,$d' '/^require_commands() {$/,$d'; do
		if sed "$script" "$root/install.sh" | "${run[@]}" MOCK_LOG="$root/stopped" bash 2>/dev/null; then
			return 1
		fi
	done
	output=$(sed '$d' "$root/install.sh" | "${run[@]}" MOCK_LOG="$root/stopped" bash 2>&1)
	# None of these runs got as far as a script, and no run above downloaded anything.
	[[ -z $output && ! -e $root/stopped && ! -e $root/downloads ]]
	pass 'installer: release and checkout files, Go tools and Git setup selection, server or desktop, options, cut-off download'
}

test_bundle() {
	local root="$test_dir/bundle" file output
	mkdir -p "$root/empty" "$root/bad/common"
	bash common/bundle >"$root/install.sh"
	bash -n "$root/install.sh"
	# The bundle holds every script, and every file install.sh asks for by name, byte for byte. Without its last
	# line, which calls main, the bundle only defines its functions.
	while read -r file; do
		# shellcheck disable=SC2016
		bash -c 'source <(sed "\$d" "$1") && toolbox_file "$2"' -- "$root/install.sh" "$file" | cmp - "$file"
	done < <({
		printf '%s\n' common/*.sh desktop/*.sh server/*.sh
		grep -oE '(load_script|toolbox_file) [a-z]+/[a-z.-]+' install.sh | cut -d' ' -f2
	} | sort -u)
	# From an empty folder it reads lib.sh from inside itself: the preflight's checks are lib.sh's.
	printf '%s\n' 'ID=arch' 'PRETTY_NAME="Arch Linux"' >"$root/os-release"
	if output=$(cd "$root/empty" && LINUX_TOOLBOX_OS_RELEASE="$root/os-release" LINUX_TOOLBOX_NONINTERACTIVE=1 \
		bash <"$root/install.sh" 2>&1); then
		return 1
	fi
	grep -Fq 'Unsupported distribution: Arch Linux.' <<<"$output"
	# A file that would end early inside the bundle, or run into the line that ends it, is refused.
	cp install.sh "$root/bad/"
	cp common/bundle "$root/bad/common/"
	printf '%s\n' 'echo one' LINUX_TOOLBOX_END_OF_FILE 'echo two' >"$root/bad/common/lib.sh"
	if output=$(bash "$root/bad/common/bundle" 2>&1 >/dev/null); then
		return 1
	fi
	[[ $output == 'bundle: common/lib.sh has the line LINUX_TOOLBOX_END_OF_FILE, which ends a file in the bundle.' ]]
	printf 'echo one' >"$root/bad/common/lib.sh"
	if output=$(bash "$root/bad/common/bundle" 2>&1 >/dev/null); then
		return 1
	fi
	[[ $output == 'bundle: common/lib.sh does not end with a newline.' ]]
	pass 'bundle: every file inside, byte for byte, nothing read from outside, unsafe files refused'
}

test_menu() {
	local root="$test_dir/menu" output
	mkdir -p "$root"
	# A terminal of 10 lines has room for 4 of the 15 rows, between the lines that count the rows out of view.
	cat >"$root/menu.sh" <<'EOF'
set -euo pipefail
source common/lib.sh
stty rows 10
menu_rows=() menu_picked=() menu_cursor=0
for ((i = 1; i <= 15; i++)); do
	menu_rows+=("Item $i") menu_picked+=(0)
done
open_terminal
menu "$1" Title Hint
exec 3>&-
printf 'cursor %s, picked %s\n' "$menu_cursor" "${menu_picked[*]}"
EOF
	# Down four times scrolls one row and Space ticks row 5. Page Down goes to row 9. F5 (ESC [15~) types neither
	# 1 nor 5. 0 ticks row 10, End goes to the last row and Up to the one before it.
	output=$(printf '\033[B\033[B\033[B\033[B \033[6~\033[15~0\033[F\033[A\n' |
		timeout 20 script -qfec "bash '$root/menu.sh' many" /dev/null)
	grep -Fq '↓ 11 more' <<<"$output"
	grep -Fq '↑ 1 more' <<<"$output"
	grep -Fq '↑ 11 more' <<<"$output"
	grep -Fq 'cursor 13, picked 0 0 0 0 1 0 0 0 0 1 0 0 0 0 0' <<<"$output"
	# One choice: a number moves to its row, Home and j move from there, and no row has a box to tick.
	output=$(printf '7\033[Hjj \n' | timeout 20 script -qfec "bash '$root/menu.sh' one" /dev/null)
	grep -Fq 'cursor 2, picked 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0' <<<"$output"
	[[ $output != *'[ ]'* && $output != *'[x]'* ]]
	pass 'Menu: scrolls on a short terminal, reads special keys, one choice or many'
}

test_download_helper() (
	local log="$test_dir/fetch"
	# shellcheck source=common/lib.sh
	source common/lib.sh
	# shellcheck disable=SC2317,SC2329
	curl() { printf '%s\n' "$*" >>"$log"; }
	# Saved to a file, a failed transfer is tried again. Printed, it is not: curl would print its start twice.
	fetch_url https://example.test/file -o "$test_dir/file"
	fetch_url https://example.test/text
	diff -u "$log" <(printf -- "-fsSL --proto =https --tlsv1.2 --retry %s --speed-limit 1 --speed-time 60 %s\n" \
		3 "https://example.test/file -o $test_dir/file" 0 https://example.test/text)
	# With a folder of downloads made beforehand, an address that is there comes from it, saved or printed,
	# whatever else curl was to be given, and curl does not run. Any other address is downloaded.
	local saved="$test_dir/saved" name
	mkdir "$saved"
	name=$(printf '%s' 'https://example.test/file?version=51' | sha256sum)
	echo 'made beforehand' >"$saved/${name%% *}"
	: >"$log"
	LINUX_TOOLBOX_DOWNLOADS=$saved fetch_url -o "$test_dir/file" 'https://example.test/file?version=51'
	[[ $(<"$test_dir/file") == 'made beforehand' ]]
	[[ $(LINUX_TOOLBOX_DOWNLOADS=$saved fetch_url -K - 'https://example.test/file?version=51' <<<'') == 'made beforehand' ]]
	[[ ! -s $log ]]
	LINUX_TOOLBOX_DOWNLOADS=$saved fetch_url https://example.test/text
	[[ $(<"$log") == *' --retry 0 '*' https://example.test/text' ]]
	# sudo passes the folder on with the proxy settings.
	[[ $(LINUX_TOOLBOX_DOWNLOADS=$saved https_proxy='' proxy_env | tail -n 1) == "LINUX_TOOLBOX_DOWNLOADS=$saved" ]]
	pass 'downloads: HTTPS only, retried when saved to a file, taken from a folder made beforehand'
)

test_lib_loading() {
	local output repo=$PWD missing='lib.sh is missing. Run install.sh, or put lib.sh next to this script.'
	# As the installer runs a script: lib.sh in front of it, piped into bash. The step is refused after the
	# script has used lib.sh, and before it looks at the machine.
	if output=$(cat common/lib.sh desktop/install-desktop.sh | bash -s -- firefx 2>&1); then
		return 1
	fi
	[[ $output == 'Unknown step: firefx '* ]]
	# On its own, from any folder, a script reads the lib.sh beside it: in the checkout's common folder, or in
	# its own when the two were downloaded together.
	if output=$(cd / && bash "$repo/common/install-go.sh" 2>&1); then
		return 1
	fi
	[[ $output == *'Run as root, with sudo.' ]]
	if output=$(cd / && bash "$repo/desktop/install-desktop.sh" firefx 2>&1); then
		return 1
	fi
	[[ $output == 'Unknown step: firefx '* ]]
	mkdir -p "$test_dir/downloaded"
	cp common/lib.sh desktop/install-desktop.sh "$test_dir/downloaded/"
	if output=$(cd / && bash "$test_dir/downloaded/install-desktop.sh" firefx 2>&1); then
		return 1
	fi
	[[ $output == 'Unknown step: firefx '* ]]
	# Without lib.sh, piped alone or saved alone, it stops with one line that says what is missing.
	if output=$(bash <desktop/install-desktop.sh 2>&1); then
		return 1
	fi
	[[ $output == "$missing" ]]
	cp common/install-go.sh "$test_dir/alone.sh"
	if output=$(bash "$test_dir/alone.sh" 2>&1); then
		return 1
	fi
	[[ $output == "$missing" ]]
	pass 'lib.sh: in front of a piped script, beside a script run alone, one line when missing'
}

# catalog_app FS ORIGIN ID PACKAGE LAUNCHER ICON: the app catalogue of the repository ORIGIN, under FS, lists that
# one app, with a name and a summary, and its icon is a 128x128 PNG where Software looks for that origin's icons.
catalog_app() {
	local file=$1/usr/share/swcatalog/xml/$2.xml icon=$1/usr/share/swcatalog/icons/$2/128x128/$6 line
	for line in "<components version=\"1.0\" origin=\"$2\">" "    <id>$3</id>" "    <pkgname>$4</pkgname>" \
		"    <launchable type=\"desktop-id\">$5</launchable>" \
		"    <icon type=\"cached\" width=\"128\" height=\"128\">$6</icon>"; do
		grep -Fxq -- "$line" "$file" || return 1
	done
	[[ $(grep -c '<component ' "$file") == 1 ]] || return 1
	grep -q '<name>..*</name>' "$file" || return 1
	grep -q '<summary>..*</summary>' "$file" || return 1
	if command -v xmllint >/dev/null; then
		xmllint --noout "$file" || return 1
	fi
	# A PNG names itself in its bytes 2 to 4, and gives its width and height in bytes 17 to 24.
	[[ $(head -c 4 "$icon" | tail -c 3) == PNG && $(od -An -tu1 -j16 -N8 "$icon" | tr -s ' ') == ' 0 0 0 128 0 0 0 128' ]]
}

test_app_catalogs() {
	local root="$test_dir/catalogs" fs run catalogs
	fs="$root/fs"
	catalogs="$fs/usr/share/swcatalog"
	mkdir -p "$root/bin"
	# The fake sudo logs each command and runs it as it is; the catalogues go into the test folder.
	# shellcheck disable=SC2016
	printf '#!/usr/bin/env bash\necho "$*" >>"$MOCK_LOG"\nexec "$@"\n' >"$root/bin/sudo"
	chmod +x "$root/bin/sudo"
	sed "s#/usr/share/swcatalog#$fs&#g" desktop/app-catalogs.sh >"$root/app-catalogs.sh"
	cp common/lib.sh "$root/"
	run=(env MOCK_LOG="$root/log" PATH="$root/bin:$PATH")

	# None of the four makers' repositories has an app catalogue, and Software lists no app of a repository without
	# one. Each app gets one, by the ID its package gives it, with the repository's host as its origin, which
	# Software shows as the app's source.
	"${run[@]}" bash "$root/app-catalogs.sh" firefox vscode claude-desktop chatgpt
	catalog_app "$fs" packages.mozilla.org firefox.desktop firefox firefox.desktop firefox.png
	catalog_app "$fs" packages.microsoft.com com.microsoft.VSCode.desktop code com.microsoft.VSCode.desktop \
		com.microsoft.VSCode.png
	catalog_app "$fs" downloads.claude.ai com.anthropic.Claude.desktop claude-desktop com.anthropic.Claude.desktop \
		com.anthropic.Claude.png
	catalog_app "$fs" persistent.oaistatic.com com.openai.chatgpt chatgpt chatgpt.desktop com.openai.chatgpt.png
	[[ $(find "$catalogs" -type f | wc -l) == 8 ]]
	[[ $(stat -c %a "$catalogs/xml/packages.mozilla.org.xml" "$catalogs/icons/packages.mozilla.org/128x128/firefox.png" | tr '\n' ' ') == '644 644 ' ]]
	# A second run finds them as it would write them, and writes nothing.
	: >"$root/log"
	"${run[@]}" bash "$root/app-catalogs.sh" firefox vscode claude-desktop chatgpt
	[[ ! -s $root/log ]]
	# Only the steps that are named, and a step with no app of a maker's repository is passed over.
	rm -rf "$catalogs"
	"${run[@]}" bash "$root/app-catalogs.sh" upgrade chatgpt libreoffice
	[[ $(find "$catalogs" -type f | sort | tr '\n' ' ') == "$catalogs/icons/persistent.oaistatic.com/128x128/com.openai.chatgpt.png $catalogs/xml/persistent.oaistatic.com.xml " ]]
	# install.sh pipes the script to bash, with lib.sh in front of it: with the apps' icons inside, it is longer
	# than an argument of a command may be, which is how the other scripts are run.
	rm -rf "$catalogs"
	cat "$root/lib.sh" "$root/app-catalogs.sh" | "${run[@]}" bash -s -- firefox
	catalog_app "$fs" packages.mozilla.org firefox.desktop firefox firefox.desktop firefox.png
	# The user part of a setup runs without sudo, and writes none.
	rm -rf "$catalogs"
	"${run[@]}" LINUX_TOOLBOX_PART=user bash "$root/app-catalogs.sh" firefox
	[[ ! -e $catalogs ]]
	# A catalogue of that origin that another installer wrote stays as it is, without an icon of this one's
	# beside it.
	mkdir -p "$catalogs/xml"
	echo '<components version="1.0" origin="packages.microsoft.com"/>' >"$catalogs/xml/packages.microsoft.com.xml"
	"${run[@]}" bash "$root/app-catalogs.sh" vscode
	[[ $(<"$catalogs/xml/packages.microsoft.com.xml") == '<components version="1.0" origin="packages.microsoft.com"/>' ]]
	[[ ! -e $catalogs/icons ]]
	# The installer's own, it brings up to date: the text and the icon.
	rm "$catalogs/xml/packages.microsoft.com.xml"
	"${run[@]}" bash "$root/app-catalogs.sh" vscode
	sed -i 's#<name>.*</name>#<name>An older name</name>#' "$catalogs/xml/packages.microsoft.com.xml"
	: >"$catalogs/icons/packages.microsoft.com/128x128/com.microsoft.VSCode.png"
	"${run[@]}" bash "$root/app-catalogs.sh" vscode
	grep -Fxq '    <name>Visual Studio Code</name>' "$catalogs/xml/packages.microsoft.com.xml"
	catalog_app "$fs" packages.microsoft.com com.microsoft.VSCode.desktop code com.microsoft.VSCode.desktop \
		com.microsoft.VSCode.png
	pass "app catalogues: one for each maker's app, kept current, another installer's left alone"
}

test_desktop_firefox() {
	local root="$test_dir/firefox" fs run output step image theme
	fs="$root/fs"
	mkdir -p "$root/bin" "$root/home" "$fs/etc/apt/sources.list.d"
	# While MOCK_MOZILLA is set, apt has Firefox 150.0 and the language packs in MOCK_PACKS from Mozilla. Without
	# it, as when the repository is out of reach, apt has only the distribution's installer for the Snap.
	# apt-get records what it installs in MOCK_STATE, where dpkg-query reads it.
	cat >"$root/bin/mock" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >>"$MOCK_LOG"
last=${!#}
case ${0##*/} in
sudo) exec "$@" ;;
curl)
	for argument; do
		[[ $argument != https://* ]] || url=$argument
	done
	echo "key from ${url:-}" >"$last"
	;;
# The fingerprint of the key the fake curl downloaded: Anthropic's from downloads.claude.ai, unless
# MOCK_CLAUDE_KEY names another, and Mozilla's from anywhere else.
gpg)
	case $(<"$last") in
	*downloads.claude.ai*) echo "fpr:::::::::${MOCK_CLAUDE_KEY:-31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE}:" ;;
	*) echo 'fpr:::::::::35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3:' ;;
	esac
	;;
dpkg) [[ $* != --print-architecture ]] || echo amd64 ;;
dpkg-query)
	version=$(awk -v package="$last" '$1 == package {print $2; exit}' "$MOCK_STATE" 2>/dev/null)
	[[ -n $version ]] || exit 1
	case $* in
	*Status*) echo 'install ok installed' ;;
	*Version*) echo "$version" ;;
	esac
	;;
apt-cache)
	# apt translates its output: this is a Portuguese system unless the caller asks for LC_ALL=C.
	[[ ${LC_ALL:-} == C ]] && label=Candidate: || label=Candidato:
	candidate=1:1snap1-0ubuntu11
	[[ -z ${MOCK_MOZILLA:-} ]] || candidate=150.0~build1
	case $1:$last in
	policy:firefox) echo "  $label $candidate" ;;
	policy:*)
		# Mozilla's packs come from its repository; the others (LibreOffice's) from the distribution.
		[[ " ${MOCK_PACKS:-} " == *" $last "* && (-n ${MOCK_MOZILLA:-} || $last != firefox-*) ]] || candidate='(none)'
		echo "  $label $candidate"
		;;
	madison:firefox)
		echo '   firefox | 1:1snap1-0ubuntu11 | http://archive.ubuntu.com/ubuntu stonking/main amd64 Packages'
		[[ -z ${MOCK_MOZILLA:-} ]] ||
			echo '   firefox | 150.0~build1 | https://packages.mozilla.org/apt mozilla/main amd64 Packages'
		;;
	esac
	;;
# The dock as Ubuntu leaves it, cut to two launchers.
gsettings)
	[[ $* != 'get org.gnome.shell favorite-apps' ]] || echo "${MOCK_FAVORITES:-['firefox.desktop', 'libreoffice-writer.desktop']}"
	# For the theme service: the style, the theme GTK 3 has, and the accent of a GNOME that has one.
	[[ $* != 'get org.gnome.desktop.interface color-scheme' ]] || echo "'${MOCK_STYLE:-default}'"
	[[ $* != 'get org.gnome.desktop.interface gtk-theme' ]] || echo "'Adwaita'"
	[[ $* != 'get org.gnome.desktop.interface accent-color' ]] || {
		[[ -n ${MOCK_ACCENT:-} ]] || exit 1
		echo "'$MOCK_ACCENT'"
	}
	[[ $* != 'monitor org.gnome.desktop.interface' ]] || printf '%s\n' "gtk-theme: 'Adwaita'" ${MOCK_CHANGES:+"$MOCK_CHANGES"}
	;;
# An image's part starts a settings bus of its own: here a process that only waits to be stopped, at an address
# nothing answers on. dconf then lists the settings the steps wrote.
dbus-daemon)
	[[ -z ${MOCK_NO_BUS:-} ]] || exit 1
	sleep 300 >/dev/null 2>&1 &
	printf '%s\n' unix:path=/nonexistent/linux-toolbox-test "$!" | tee "$MOCK_STATE.bus"
	;;
dconf) [[ $1 != dump ]] || printf '%s\n' '[org/gnome/shell]' "favorite-apps=['firefox.desktop']" ;;
# Adwaita's style sheets as GTK 3's library holds them, cut to a few rules: its blue and two shades of it, a
# rule and a colour name with none, a comment and an animation. The dark one has a blue of its own.
gresource)
	[[ -z ${MOCK_NO_ADWAITA:-} ]] || exit 1
	case $* in
	extract\ */libgtk-3.so.0\ /org/gtk/libgtk/theme/Adwaita/gtk-contained.css)
		printf '%s\n' '/* Buttons } */' 'button { color: #2e3436; border-color: #3584e4; }' 'check:checked,' \
			'radio:checked { background-image: linear-gradient(#185fb4, rgba(53, 132, 228, 0.5)); color: #ffffff; }' \
			'@keyframes pulse { from { color: #3584e4; } to { color: #000000; } }' 'label { color: #2e3436; }' \
			'entry:focus { box-shadow: inset 0 0 0 1px #9ac2f2, 0 1px rgba(0, 0, 0, 0.07); }' \
			'@define-color theme_fg_color #2e3436;' '@define-color theme_selected_bg_color #3584e4;'
		;;
	extract\ */libgtk-3.so.0\ /org/gtk/libgtk/theme/Adwaita/gtk-contained-dark.css)
		printf '%s\n' 'row:selected { background-color: #15539e; border-color: #030c17; }' \
			'@define-color theme_selected_bg_color #15539e;'
		;;
	*) exit 1 ;;
	esac
	;;
apt-get)
	# MOCK_LOCKED names a file: until it is there, another apt holds the lists lock and the update fails.
	if [[ " $* " == *' update '* && -n ${MOCK_LOCKED:-} && ! -e $MOCK_LOCKED ]]; then
		touch "$MOCK_LOCKED"
		echo 'E: Could not get lock /var/lib/apt/lists/lock. It is held by process 1 (apt-get)' >&2
		exit 100
	fi
	[[ " $* " == *' install '* ]] || exit 0
	for package; do
		case $package in
		firefox*) echo "$package 150.0~build1" ;;
		libreoffice-*) printf '%s 4:26.8.2.2-0ubuntu1\n' "$package" libreoffice-core ;;
		gnome-software*) echo "$package 50.3-1" ;;
		packagekit) echo "$package 1.3.1-1" ;;
		simple-scan) echo "$package 50.0-1" ;;
		esac >>"$MOCK_STATE"
	done
	;;
# A remote is there once remote-add has run for it (its name comes before the file), for the system or with --user
# for you, and an app once install has.
# The GTK check of the GNOME Software step: draws, fails, or nothing when it cannot tell.
python3) echo "${MOCK_GTK_JXL:-}" ;;
# Inside a chroot (an OS installer's) while MOCK_CHROOT is set.
ischroot) [[ -n ${MOCK_CHROOT:-} ]] ;;
flatpak)
	scope=system
	[[ " $* " != *' --user '* ]] || scope=user
	case $1 in
	remotes) for remote in flathub flatpark; do [[ ! -e $MOCK_STATE.$scope-$remote ]] || echo "$remote"; done ;;
	remote-add) touch "$MOCK_STATE.$scope-${*: -2:1}" ;;
	install) printf '%s\t0.2.2\n' "$last" >>"$MOCK_STATE.flatpaks" ;;
	list) [[ ! -e $MOCK_STATE.flatpaks ]] || cat "$MOCK_STATE.flatpaks" ;;
	esac
	;;
esac
EOF
	chmod +x "$root/bin/mock"
	for command in sudo curl gpg dpkg dpkg-query apt-cache apt-get apt-mark gnome-shell gsettings gresource flatpak python3 code systemctl ischroot \
		dbus-daemon dconf; do
		ln -s mock "$root/bin/$command"
	done
	# Run with the system's settings folder moved into the test folder; the fake sudo runs each command as it is.
	sed -e "s#/etc/#$fs/etc/#g" -e "s#/proc/#$fs/proc/#g" -e "s#^system_apps=#&$fs#" -e "s#^local_extensions=#&$fs#" \
		-e "s#^system_usr=#&$fs#" -e "s#/usr/share/keyrings/#$fs/usr/share/keyrings/#g" \
		-e "s#/var/lib/swcatalog/#$fs/var/lib/swcatalog/#g" -e "s#/usr/local/libexec/#$fs/usr/local/libexec/#g" \
		desktop/install-desktop.sh >"$root/install-desktop.sh"
	sed "s#/usr/share/swcatalog#$fs&#g" desktop/app-catalogs.sh >"$root/app-catalogs.sh"
	cp common/lib.sh "$root/"
	# No display: the GNOME Software step cannot check GTK, and converts the icons.
	run=(env -u LC_ALL -u LC_MESSAGES -u WAYLAND_DISPLAY -u DISPLAY MOCK_LOG="$root/log" MOCK_STATE="$root/state" PATH="$root/bin:$PATH"
		HOME="$root/home" MOCK_PACKS='firefox-l10n-pt-pt firefox-l10n-de')

	# apt-get update succeeds without Mozilla's repository. The step stops before the Snap installer is installed.
	if output=$("${run[@]}" LANG=pt_PT.UTF-8 bash "$root/install-desktop.sh" firefox 2>&1); then
		return 1
	fi
	grep -Fq 'apt has no Firefox from packages.mozilla.org' <<<"$output"
	grep -Fqx 'apt-get update -qq' "$root/log"
	if grep -q '^apt-get .* install ' "$root/log"; then
		return 1
	fi

	# Both updates of apt's lists wait while another apt holds their lock: the system upgrade's, and a step's
	# own. The fake sleep makes the wait instant.
	mkdir "$root/quick"
	ln -s ../bin/mock "$root/quick/sleep"
	for step in upgrade firefox; do
		: >"$root/log"
		rm -f "$root/locked"
		output=$("${run[@]}" MOCK_LOCKED="$root/locked" PATH="$root/quick:$root/bin:$PATH" \
			bash "$root/install-desktop.sh" "$step" 2>&1) || [[ $step == firefox ]]
		[[ $(grep -c '^apt-get update -qq$' "$root/log") == 2 ]]
		grep -Fqx 'sleep 10' "$root/log"
		if grep -Fq 'Could not get lock' <<<"$output"; then
			return 1
		fi
	done
	grep -Fq 'apt has no Firefox from packages.mozilla.org' <<<"$output"

	# With the repository: Firefox, and the language pack for the region, which Mozilla makes for Portugal.
	output=$("${run[@]}" MOCK_MOZILLA=1 LANG=pt_PT.UTF-8 bash "$root/install-desktop.sh" firefox)
	grep -Fq 'Firefox 150.0 from Mozilla' <<<"$output"
	grep -Fq 'firefox-l10n-pt-pt installed' <<<"$output"
	grep -Fqx 'URIs: https://packages.mozilla.org/apt' "$fs/etc/apt/sources.list.d/mozilla.sources"
	[[ $("${run[@]}" MOCK_MOZILLA=1 bash "$root/install-desktop.sh" --status firefox) == $'firefox\tMozilla 150.0' ]]
	# Run again in German, nothing is installed but the pack for the language: there is none for Germany alone.
	: >"$root/log"
	"${run[@]}" MOCK_MOZILLA=1 LANG=de_DE.UTF-8 bash "$root/install-desktop.sh" firefox >/dev/null
	[[ $(grep '^apt-get ' "$root/log") == 'apt-get '*' install -y firefox-l10n-de' ]]
	# US English needs no pack, and a Firefox that is already Mozilla's needs no apt at all.
	: >"$root/log"
	"${run[@]}" MOCK_MOZILLA=1 LANG=en_US.UTF-8 bash "$root/install-desktop.sh" firefox >/dev/null
	if grep -q '^apt-get ' "$root/log"; then
		return 1
	fi
	# A Firefox whose version Mozilla's repository does not have is the distribution's.
	echo 'firefox 140.0+linuxmint1' >"$root/state"
	[[ $("${run[@]}" MOCK_MOZILLA=1 bash "$root/install-desktop.sh" --status firefox) == $'firefox\tdistribution 140.0' ]]

	# --sources adds the key, the repository and apt's settings for the steps that have one, and runs no apt-get.
	# After install.sh's one update of apt's lists, the step installs without another.
	rm -rf "${fs:?}/etc" "$root/state"
	: >"$root/log"
	"${run[@]}" MOCK_MOZILLA=1 bash "$root/install-desktop.sh" --sources firefox libreoffice >/dev/null
	[[ -s $fs/etc/apt/keyrings/packages.mozilla.org.asc && -e $fs/etc/apt/sources.list.d/mozilla.sources ]]
	# Run on its own, the script has app-catalogs.sh beside it, and runs it for its steps: Firefox is in Software
	# by Mozilla's repository, and LibreOffice, the distribution's, needs no catalogue.
	catalog_app "$fs" packages.mozilla.org firefox.desktop firefox firefox.desktop firefox.png
	[[ $(ls "$fs/usr/share/swcatalog/xml") == packages.mozilla.org.xml ]]
	[[ -e $fs/etc/apt/preferences.d/mozilla && ! -e $root/state ]]
	if grep -q '^apt-get ' "$root/log"; then
		return 1
	fi
	"${run[@]}" MOCK_MOZILLA=1 LINUX_TOOLBOX_APT_FRESH=1 LANG=en_US.UTF-8 bash "$root/install-desktop.sh" firefox >/dev/null
	[[ $(grep '^apt-get ' "$root/log") == 'apt-get '*' install -y --allow-downgrades firefox' ]]

	# The Snap's profile is copied when there is none yet. A Firefox from the Snap that is still open stops the
	# copy when nobody can say yes to closing it. It is found by the program it runs, not by its command line:
	# install.sh passes this script to bash -c, and the script's own text names the Snap's folder.
	mkdir -p "$root/home/snap/firefox/common/.mozilla/firefox/abc.default" "$fs/proc/4242"
	ln -s /snap/firefox/1/usr/lib/firefox/firefox "$fs/proc/4242/exe"
	if output=$("${run[@]}" LINUX_TOOLBOX_NONINTERACTIVE=1 bash "$root/install-desktop.sh" --snap-profile 2>&1); then
		return 1
	fi
	grep -Fq 'Close Firefox first' <<<"$output"
	rm -r "$fs/proc/4242"
	output=$("${run[@]}" bash -c "$(<"$root/lib.sh")"$'\n'"$(<"$root/install-desktop.sh")" -- --snap-profile)
	grep -Fq "Firefox's Snap profile copied to ~/.mozilla/firefox" <<<"$output"
	[[ -d $root/home/.mozilla/firefox/abc.default ]]

	# A machine set up from Mozilla's own instructions has mozilla.list: it is kept, with no second source and no key.
	rm -rf "${fs:?}/etc" "$root/state"
	mkdir -p "$fs/etc/apt/sources.list.d"
	echo 'deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main' \
		>"$fs/etc/apt/sources.list.d/mozilla.list"
	output=$("${run[@]}" MOCK_MOZILLA=1 LANG=en_US.UTF-8 bash "$root/install-desktop.sh" firefox)
	grep -Fq 'Kept the Mozilla repository that is already configured' <<<"$output"
	grep -Fq 'Firefox 150.0 from Mozilla' <<<"$output"
	[[ ! -e $fs/etc/apt/sources.list.d/mozilla.sources && ! -e $fs/etc/apt/keyrings ]]
	# A source that is switched off is not one apt reads, so the repository is added all the same: an entry of
	# apt's current format with "Enabled: no", whatever the case, and one whose lines are comments.
	rm -rf "${fs:?}/etc" "$root/state"
	mkdir -p "$fs/etc/apt/sources.list.d"
	printf '%s\n' 'Types: deb' 'URIs: https://packages.mozilla.org/apt' 'Suites: mozilla' 'Components: main' 'enabled: No' '' \
		'# Types: deb' '# URIs: https://packages.mozilla.org/apt' >"$fs/etc/apt/sources.list.d/theirs.sources"
	output=$("${run[@]}" MOCK_MOZILLA=1 LANG=en_US.UTF-8 bash "$root/install-desktop.sh" firefox)
	[[ $output != *'Kept the Mozilla repository'* ]]
	grep -Fqx 'URIs: https://packages.mozilla.org/apt' "$fs/etc/apt/sources.list.d/mozilla.sources"
	# One that is on is kept, in a file that also has entries that are off or another repository's.
	rm -rf "${fs:?}/etc" "$root/state"
	mkdir -p "$fs/etc/apt/sources.list.d"
	printf '%s\n' 'Types: deb' 'URIs: https://example.org/apt' 'Suites: stable' 'Enabled: no' '' \
		'Types: deb' 'URIs: https://packages.mozilla.org/apt' 'Suites: mozilla' 'Components: main' 'Enabled: yes' \
		>"$fs/etc/apt/sources.list.d/theirs.sources"
	output=$("${run[@]}" MOCK_MOZILLA=1 LANG=en_US.UTF-8 bash "$root/install-desktop.sh" firefox)
	grep -Fq 'Kept the Mozilla repository that is already configured' <<<"$output"
	[[ ! -e $fs/etc/apt/sources.list.d/mozilla.sources ]]
	# Claude Desktop's repository is written in apt's current format, as Mozilla's and Microsoft's are, for this
	# machine's architecture alone. The package then adds no claude-desktop.list of its own: it finds the
	# repository in this file.
	rm -rf "${fs:?}/etc" "${fs:?}/usr/share/keyrings" "$root/state"
	output=$("${run[@]}" bash "$root/install-desktop.sh" --sources claude-desktop)
	diff -u <(printf '%s\n' 'Types: deb' 'URIs: https://downloads.claude.ai/claude-desktop/apt/stable' 'Suites: stable' \
		'Components: main' 'Architectures: amd64' "Signed-By: $fs/usr/share/keyrings/claude-desktop-archive-keyring.asc") \
		"$fs/etc/apt/sources.list.d/claude-desktop.sources"
	[[ -s $fs/usr/share/keyrings/claude-desktop-archive-keyring.asc && $(ls "$fs/etc/apt/sources.list.d") == claude-desktop.sources ]]
	# The key is checked against the fingerprint Anthropic publishes, the one the Claude Code step checks too.
	grep -Fq 'Signing key installed, fingerprint 31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE' <<<"$output"
	# Another key served in its place stops the run before apt is given the key or the source.
	rm -rf "${fs:?}/etc" "${fs:?}/usr/share/keyrings"
	if output=$("${run[@]}" MOCK_CLAUDE_KEY=0000000000000000000000000000000000000000 bash "$root/install-desktop.sh" \
		--sources claude-desktop 2>&1); then
		return 1
	fi
	grep -Fq 'does not have the expected fingerprint 31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE' <<<"$output"
	[[ ! -e $fs/usr/share/keyrings && ! -e $fs/etc/apt/sources.list.d/claude-desktop.sources ]]
	# A machine that has the older claude-desktop.list, from Anthropic's own instructions or an earlier run, keeps it.
	rm -rf "${fs:?}/etc" "${fs:?}/usr/share/keyrings"
	mkdir -p "$fs/etc/apt/sources.list.d"
	echo 'deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/claude-desktop-archive-keyring.asc] https://downloads.claude.ai/claude-desktop/apt/stable stable main' \
		>"$fs/etc/apt/sources.list.d/claude-desktop.list"
	output=$("${run[@]}" bash "$root/install-desktop.sh" --sources claude-desktop)
	grep -Fq 'Kept the Claude Desktop repository that is already configured' <<<"$output"
	[[ $(ls "$fs/etc/apt/sources.list.d") == claude-desktop.list && ! -e $fs/usr/share/keyrings ]]
	# ChatGPT: OpenAI's repository and its key, and no package. OpenAI serves the key at no address, so the
	# script carries the one OpenAI's package does, and downloads nothing.
	rm -rf "${fs:?}/etc" "${fs:?}/usr/share/keyrings" "$root/state"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status chatgpt) == $'chatgpt\tno repository' ]]
	# apt knows no ChatGPT until its lists are updated. Here it knows none after that either, as on a machine
	# OpenAI builds no package for: the step says so, and does not fail.
	: >"$root/log"
	output=$("${run[@]}" bash "$root/install-desktop.sh" chatgpt)
	diff -u <(printf '%s\n' 'Types: deb' 'URIs: https://persistent.oaistatic.com/codex-app-prod/linux/deb' 'Suites: stable' \
		'Components: main' 'Architectures: amd64' "Signed-By: $fs/usr/share/keyrings/chatgpt-archive-keyring.gpg") \
		"$fs/etc/apt/sources.list.d/chatgpt.sources"
	[[ $(sha256sum <"$fs/usr/share/keyrings/chatgpt-archive-keyring.gpg") == 'e8851412e552bdda220e0c88bbb3e6e2af46d4240b40ed0230cf167e7a60499c  -' ]]
	grep -q '^apt-get update' "$root/log"
	if grep -Eq '^curl |^apt-get .* install ' "$root/log"; then
		return 1
	fi
	grep -Fq "apt finds no ChatGPT in OpenAI's repository for this machine" <<<"$output"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status chatgpt) == $'chatgpt\trepository added' ]]
	# OpenAI's repository has no app catalogue: with the installer's, Software lists ChatGPT before it is installed.
	catalog_app "$fs" persistent.oaistatic.com com.openai.chatgpt chatgpt chatgpt.desktop com.openai.chatgpt.png
	# With the package in apt's lists, the step names the command that installs it. A second run changes nothing,
	# so it does not update the lists again.
	: >"$root/log"
	output=$("${run[@]}" MOCK_PACKS=chatgpt bash "$root/install-desktop.sh" chatgpt)
	grep -Fq "OpenAI's repository added: \"sudo apt install chatgpt\" installs ChatGPT" <<<"$output"
	if grep -q '^apt-get ' "$root/log"; then
		return 1
	fi
	# Nor does a catalogue that was missing, as after an earlier release of the installer: it is written, and
	# apt's lists are as good as they were.
	rm -rf "${fs:?}/usr/share/swcatalog"
	"${run[@]}" MOCK_PACKS=chatgpt bash "$root/install-desktop.sh" chatgpt >/dev/null
	catalog_app "$fs" persistent.oaistatic.com com.openai.chatgpt chatgpt chatgpt.desktop com.openai.chatgpt.png
	if grep -q '^apt-get ' "$root/log"; then
		return 1
	fi
	# Run by install.sh, the script is an argument of bash and has no file beside it: install.sh runs
	# app-catalogs.sh itself, and this script writes no catalogue.
	rm -rf "${fs:?}/usr/share/swcatalog"
	"${run[@]}" MOCK_PACKS=chatgpt bash -c "$(<"$root/lib.sh")"$'\n'"$(<"$root/install-desktop.sh")" -- --sources chatgpt
	[[ ! -e $fs/usr/share/swcatalog ]]
	# Installed, by you: the state reads its version, and the step leaves it to apt's updates.
	echo 'chatgpt 26.1218.51550' >"$root/state"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status chatgpt) == $'chatgpt\t26.1218.51550' ]]
	output=$("${run[@]}" MOCK_PACKS=chatgpt bash "$root/install-desktop.sh" chatgpt)
	grep -Fq "ChatGPT 26.1218.51550, updated from OpenAI's repository" <<<"$output"
	rm -f "$root/state"
	# The repository in another file, as OpenAI's package leaves it when it was installed first, is kept.
	rm -rf "${fs:?}/etc" "${fs:?}/usr/share/keyrings"
	mkdir -p "$fs/etc/apt/sources.list.d"
	printf '%s\n' 'Types: deb' 'URIs: https://persistent.oaistatic.com/codex-app-prod/linux/deb' 'Suites: stable' \
		>"$fs/etc/apt/sources.list.d/openai.sources"
	output=$("${run[@]}" bash "$root/install-desktop.sh" --sources chatgpt)
	grep -Fq 'Kept the ChatGPT repository that is already configured' <<<"$output"
	[[ $(ls "$fs/etc/apt/sources.list.d") == openai.sources && ! -e $fs/usr/share/keyrings ]]
	rm -f "$fs/etc/apt/sources.list.d/openai.sources"
	# Debian's dock pins Firefox ESR, which the step removes: Mozilla's Firefox takes its place there, and moves
	# there when it is pinned too. Its system part leaves the dock alone.
	mkdir -p "$fs/usr/share/applications"
	touch "$fs/usr/share/applications/firefox.desktop"
	: >"$root/log"
	"${run[@]}" MOCK_MOZILLA=1 MOCK_FAVORITES="['firefox-esr.desktop', 'org.gnome.Nautilus.desktop']" LANG=en_US.UTF-8 \
		LINUX_TOOLBOX_PART=system bash "$root/install-desktop.sh" firefox >/dev/null
	if grep -q '^gsettings ' "$root/log"; then
		return 1
	fi
	output=$("${run[@]}" MOCK_FAVORITES="['firefox-esr.desktop', 'org.gnome.Nautilus.desktop']" LANG=en_US.UTF-8 \
		LINUX_TOOLBOX_PART=user bash "$root/install-desktop.sh" firefox)
	grep -Fq "firefox takes firefox-esr's place in the dock" <<<"$output"
	grep -Fqx "gsettings set org.gnome.shell favorite-apps ['firefox.desktop', 'org.gnome.Nautilus.desktop']" "$root/log"
	"${run[@]}" MOCK_FAVORITES="['org.gnome.Nautilus.desktop', 'firefox-esr.desktop', 'firefox.desktop']" LANG=en_US.UTF-8 \
		LINUX_TOOLBOX_PART=user bash "$root/install-desktop.sh" firefox >/dev/null
	grep -Fqx "gsettings set org.gnome.shell favorite-apps ['org.gnome.Nautilus.desktop', 'firefox.desktop']" "$root/log"

	# LibreOffice: its three apps, the GNOME integration, and the pack for the language where there is none for
	# the region, with GNOME's Document Scanner. In the dock, the Start Center with the toolbox's icon takes Writer's place.
	mkdir -p "$fs/usr/share/applications"
	printf '%s\n' '[Desktop Entry]' 'Icon=libreoffice-startcenter' 'Exec=libreoffice %U' \
		'[Desktop Action Writer]' 'Icon=libreoffice-writer' >"$fs/usr/share/applications/libreoffice-startcenter.desktop"
	: >"$root/log"
	output=$("${run[@]}" MOCK_PACKS='libreoffice-l10n-pt' LANG=pt_PT.UTF-8 bash "$root/install-desktop.sh" libreoffice)
	[[ $(grep '^apt-get ' "$root/log") == 'apt-get '*' install -y libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-gnome simple-scan libreoffice-l10n-pt' ]]
	grep -Fq 'LibreOffice 26.8.2.2: Writer, Calc and Impress' <<<"$output"
	grep -Fq 'Document Scanner 50.0' <<<"$output"
	cmp -s desktop/libreoffice-startcenter-custom.svg \
		"$root/home/.local/share/icons/hicolor/scalable/apps/libreoffice-startcenter-custom.svg"
	output=$(<"$root/home/.local/share/applications/libreoffice-startcenter.desktop")
	[[ $output == $'[Desktop Entry]\nIcon=libreoffice-startcenter-custom\nExec=libreoffice %U\n[Desktop Action Writer]\nIcon=libreoffice-writer' ]]
	grep -Fqx "gsettings set org.gnome.shell favorite-apps ['firefox.desktop']" "$root/log"
	grep -Fqx "gsettings set org.gnome.shell favorite-apps ['firefox.desktop', 'libreoffice-writer.desktop', 'libreoffice-startcenter.desktop']" "$root/log"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status libreoffice) == $'libreoffice\t26.8.2.2' ]]
	# Its system part leaves your launchers and dock alone; its user part installs nothing, and adds no
	# repository or package pin either, with VS Code and the GNOME look beside it.
	rm "$root/home/.local/share/applications/libreoffice-startcenter.desktop"
	: >"$root/log"
	"${run[@]}" LINUX_TOOLBOX_PART=system bash "$root/install-desktop.sh" libreoffice >/dev/null
	[[ ! -e $root/home/.local/share/applications/libreoffice-startcenter.desktop ]]
	if grep -q '^gsettings ' "$root/log"; then
		return 1
	fi
	: >"$root/log"
	# It may read what is installed, as the look step does for Yaru's icons, but runs nothing as root.
	mkdir -p "$fs/usr/lib/x86_64-linux-gnu"
	: >"$fs/usr/lib/x86_64-linux-gnu/libgtk-3.so.0"
	output=$("${run[@]}" LINUX_TOOLBOX_PART=user bash "$root/install-desktop.sh" vscode libreoffice look)
	[[ $output != *'LibreOffice 26.8.2.2'* && -e $root/home/.local/share/applications/libreoffice-startcenter.desktop ]]
	# GTK 3 apps get GNOME's accent colour: the rules of GTK 3's Adwaita that carry its blue, each with only what
	# has it and a name where the blue was, a shade as that name mixed with black or white, and the colour name
	# the theme gives apps. The comment, the animation and the rule with no blue are left out.
	grep -Fq 'Adwaita following light/dark and the accent colour' <<<"$output"
	diff -u - "$root/home/.local/share/linux-toolbox/gtk3-accent.css" <<-'CSS'
		@define-color linux_toolbox_accent_k27 mix(@linux_toolbox_accent, black, 0.27);
		@define-color linux_toolbox_accent_w50 mix(@linux_toolbox_accent, white, 0.50);
		button { border-color: @linux_toolbox_accent; }
		check:checked, radio:checked { background-image: linear-gradient(@linux_toolbox_accent_k27, alpha(@linux_toolbox_accent, 0.5)); }
		entry:focus { box-shadow: inset 0 0 0 1px @linux_toolbox_accent_w50, 0 1px rgba(0, 0, 0, 0.07); }
		@define-color theme_selected_bg_color @linux_toolbox_accent;
	CSS
	diff -u - "$root/home/.local/share/linux-toolbox/gtk3-accent-dark.css" <<-'CSS'
		@define-color linux_toolbox_accent_k85 mix(@linux_toolbox_accent, black, 0.85);
		row:selected { background-color: @linux_toolbox_accent; border-color: @linux_toolbox_accent_k85; }
		@define-color theme_selected_bg_color @linux_toolbox_accent;
	CSS
	cp "$root/home/.local/share/linux-toolbox/gtk3-accent.css" "$root/accent.css"
	# The theme service, as a login starts it. With GNOME's own blue, or on a GNOME with no accent setting, it
	# writes nothing. With another accent it writes the colour beside your gtk.css for GTK 3, which gets one
	# line in front of what it has; the rules are the dark ones in dark style. Back on blue, the colour goes
	# and the line stays. A change of the accent or the style is taken, and one of another setting is not.
	# It also reads the rules an image's part left for every user, in /usr/local/share: here that is a folder of
	# the test's, so that a machine set up from the image, which has those rules, gives the same result.
	grep -Fq ' /usr/local/share; do' "$root/home/.local/bin/gtk3-theme-auto"
	sed "s|/usr/local/share; do|$root/share; do|" "$root/home/.local/bin/gtk3-theme-auto" >"$root/gtk3-theme-auto"
	theme=("${run[@]}" sh "$root/gtk3-theme-auto")
	"${theme[@]}"
	MOCK_ACCENT=blue "${theme[@]}"
	[[ ! -e $root/home/.config/gtk-3.0 ]]
	mkdir -p "$root/home/.config/gtk-3.0"
	echo '/* mine */' >"$root/home/.config/gtk-3.0/gtk.css"
	MOCK_ACCENT=orange "${theme[@]}"
	MOCK_ACCENT=orange "${theme[@]}"
	diff -u <(printf '%s\n' '@import url("linux-toolbox-accent.css");' '/* mine */') "$root/home/.config/gtk-3.0/gtk.css"
	[[ $(tail -n +2 "$root/home/.config/gtk-3.0/linux-toolbox-accent.css") == "@import url(\"$root/home/.local/share/linux-toolbox/gtk3-accent.css\");"$'\n''@define-color linux_toolbox_accent #ed5b00;' ]]
	: >"$root/log"
	MOCK_ACCENT=purple MOCK_STYLE=prefer-dark "${theme[@]}"
	[[ $(tail -n +2 "$root/home/.config/gtk-3.0/linux-toolbox-accent.css") == "@import url(\"$root/home/.local/share/linux-toolbox/gtk3-accent-dark.css\");"$'\n''@define-color linux_toolbox_accent #9141ac;' ]]
	grep -Fqx 'gsettings set org.gnome.desktop.interface gtk-theme Adwaita-dark' "$root/log"
	[[ $(grep -c '^gsettings get org.gnome.desktop.interface accent-color$' "$root/log") == 1 ]]
	: >"$root/log"
	MOCK_ACCENT=blue MOCK_CHANGES="accent-color: 'blue'" "${theme[@]}"
	[[ $(grep -c '^gsettings get org.gnome.desktop.interface accent-color$' "$root/log") == 2 ]]
	[[ $(wc -l <"$root/home/.config/gtk-3.0/linux-toolbox-accent.css") == 1 ]]
	diff -u <(printf '%s\n' '@import url("linux-toolbox-accent.css");' '/* mine */') "$root/home/.config/gtk-3.0/gtk.css"
	# Where GTK 3's Adwaita cannot be read, the step says so and writes no rules; the service then leaves GTK 3
	# apps their blue.
	rm -r "$root/home/.local/share/linux-toolbox" "$root/home/.config/gtk-3.0"
	output=$("${run[@]}" MOCK_NO_ADWAITA=1 LINUX_TOOLBOX_PART=user bash "$root/install-desktop.sh" look)
	grep -Fq "GTK 3's Adwaita could not be read" <<<"$output"
	[[ $output != *'and the accent colour'* && ! -e $root/home/.local/share/linux-toolbox/gtk3-accent.css ]]
	MOCK_ACCENT=orange "${theme[@]}"
	[[ ! -e $root/home/.config/gtk-3.0 ]]
	: >"$root/log"
	output=$("${run[@]}" LINUX_TOOLBOX_PART=user bash "$root/install-desktop.sh" vscode libreoffice look)
	grep -Fq 'Claude Code extension installed' <<<"$output"
	grep -Fq 'Super+D shows the desktop' <<<"$output"
	if grep -Eq '^(apt-get|sudo) ' "$root/log"; then
		return 1
	fi
	grep -q '^gsettings set org.gnome.shell favorite-apps ' "$root/log"
	# An image's part, as root in an OS installer: the same launcher, icon, dock and look, as the defaults of every
	# user. The launcher and icon go where every user's GNOME finds them, the settings into a database of the
	# system by way of a settings bus of the run's own, and the theme service is one systemd starts for every
	# user but the login screen's. gtk.css, a file of each account, goes where a new account's home is copied from
	# and into the home of an account that is there already; one with a gtk.css of its own keeps it, and a
	# system account gets none.
	rm -r "$root/home/.config" "$root/home/.local"
	: >"$root/log"
	image=$root/image
	mkdir -p "$image$fs/etc" "$image/home/ana" "$image/home/rui/.config/gtk-4.0" "$image/var/lib/daemon"
	mkdir -p "$image$fs/usr/lib/x86_64-linux-gnu"
	: >"$image$fs/usr/lib/x86_64-linux-gnu/libgtk-3.so.0"
	printf '%s\n' 'root:x:0:0:root:/root:/bin/bash' 'daemon:x:110:110::/var/lib/daemon:/usr/sbin/nologin' \
		'ana:x:1000:1000:Ana:/home/ana:/bin/bash' 'rui:x:1001:1001:Rui:/home/rui:/bin/bash' \
		'gone:x:1002:1002::/home/gone:/bin/bash' >"$image$fs/etc/passwd"
	echo '/* mine */' >"$image/home/rui/.config/gtk-4.0/gtk.css"
	output=$("${run[@]}" LINUX_TOOLBOX_PART=image LINUX_TOOLBOX_IMAGE_ROOT="$image" bash "$root/install-desktop.sh" libreoffice look)
	grep -Fq 'windowcontrols > button' "$image$fs/etc/skel/.config/gtk-4.0/gtk.css"
	cmp -s "$image$fs/etc/skel/.config/gtk-4.0/gtk.css" "$image/home/ana/.config/gtk-4.0/gtk.css"
	[[ $(<"$image/home/rui/.config/gtk-4.0/gtk.css") == '/* mine */' ]]
	[[ ! -e $image/var/lib/daemon/.config && ! -e $image/home/gone ]]
	grep -Fq "Desktop settings published as every user's defaults" <<<"$output"
	[[ ! -e $root/home/.config && ! -e $root/home/.local ]]
	cmp -s desktop/libreoffice-startcenter-custom.svg \
		"$image/usr/local/share/icons/hicolor/scalable/apps/libreoffice-startcenter-custom.svg"
	[[ -e $image/usr/local/share/applications/libreoffice-startcenter.desktop ]]
	[[ $(grep -n -m1 -e '^dbus-daemon --session --fork ' -e '^gsettings set ' "$root/log") == 1:dbus-daemon* ]]
	grep -q '^gsettings set org.gnome.shell favorite-apps ' "$root/log"
	grep -Fqx "gsettings set org.gnome.desktop.wm.keybindings show-desktop ['<Super>d']" "$root/log"
	[[ -x $image$fs/usr/local/libexec/linux-toolbox/gtk3-theme-auto ]]
	output=$(<"$image$fs/etc/systemd/user/gtk3-theme-auto.service")
	[[ $output == *$'\nConditionUser=!@system\n'* && $output == *$'\nExecStart='*'/usr/local/libexec/linux-toolbox/gtk3-theme-auto'$'\n'* ]]
	[[ $output != *%h* ]]
	grep -Fqx "systemctl --root=$image --global enable gtk3-theme-auto.service" "$root/log"
	# The accent's rules are there for every user, from the GTK 3 of the new system, and no home gets a file
	# for GTK 3: each user's service writes theirs.
	cmp -s "$root/accent.css" "$image/usr/local/share/linux-toolbox/gtk3-accent.css"
	[[ -s $image/usr/local/share/linux-toolbox/gtk3-accent-dark.css ]]
	grep -Fqx "gresource extract $image$fs/usr/lib/x86_64-linux-gnu/libgtk-3.so.0 /org/gtk/libgtk/theme/Adwaita/gtk-contained.css" "$root/log"
	[[ ! -e $image/home/ana/.config/gtk-3.0 && ! -e $image$fs/etc/skel/.config/gtk-3.0 ]]
	if grep -q '^systemctl --user ' "$root/log"; then
		return 1
	fi
	diff -u <(printf '%s\n' user-db:user system-db:linux_toolbox) "$image$fs/etc/dconf/profile/user"
	[[ $(tail -n +2 "$image$fs/etc/dconf/db/linux_toolbox.d/00-defaults") == $'[org/gnome/shell]\nfavorite-apps=[\'firefox.desktop\']' ]]
	grep -Fqx "dconf update $image$fs/etc/dconf/db" "$root/log"
	# Each step's run stops the bus it started. A second run adds nothing to the profile.
	if kill -0 "$(tail -n 1 "$root/state.bus")" 2>/dev/null; then
		return 1
	fi
	# An extension unpacked by root is made readable for every user: its metadata.json comes out as root's alone.
	mkdir -p "$image/usr/local/share/gnome-shell/extensions/dock@test"
	(umask 077 && echo '{}' >"$image/usr/local/share/gnome-shell/extensions/dock@test/metadata.json")
	"${run[@]}" LINUX_TOOLBOX_PART=image LINUX_TOOLBOX_IMAGE_ROOT="$image" bash "$root/install-desktop.sh" look >/dev/null
	[[ $(wc -l <"$image$fs/etc/dconf/profile/user") == 2 ]]
	[[ $(stat -c %a "$image/usr/local/share/gnome-shell/extensions/dock@test/metadata.json") == 644 ]]
	# With no settings bus to start, the system's half still runs, and the desktop's defaults are left alone.
	rm -r "$image"
	: >"$root/log"
	output=$("${run[@]}" MOCK_NO_BUS=1 LINUX_TOOLBOX_PART=image LINUX_TOOLBOX_IMAGE_ROOT="$image" \
		bash "$root/install-desktop.sh" libreoffice look)
	grep -Fq "the desktop's defaults are left as they are" <<<"$output"
	grep -Fq 'LibreOffice 26.8.2.2' <<<"$output"
	[[ ! -e $image$fs/etc/dconf && ! -e $image/usr/local/share/applications ]]
	if grep -q '^gsettings set ' "$root/log"; then
		return 1
	fi
	# GNOME Software with the Flatpak plugin and Flathub. unattended-upgrades goes back to the distribution's
	# settings: the files this script wrote before are removed, and the distribution's own stay.
	mkdir -p "$fs/etc/apt/apt.conf.d"
	touch "$fs/etc/apt/apt.conf.d/"{51unattended-upgrades-mozilla,99linux-toolbox-no-unattended-upgrades,50unattended-upgrades}
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software) == $'software\tnot installed' ]]
	output=$("${run[@]}" bash "$root/install-desktop.sh" software)
	grep -Fq 'GNOME Software 50.3 with Flatpak, Flathub and FlatPark' <<<"$output"
	# Each remote's file is downloaded (fetch_url, which an install from the image serves from the disc) and added.
	for step in flathub:https://dl.flathub.org/repo/flathub.flatpakrepo flatpark:https://dl.flatpark.org/flatpark.flatpakrepo; do
		grep -Eq "^curl .* ${step#*:} -o .*/${step%%:*}\.flatpakrepo\$" "$root/log"
		grep -Eq "^flatpak remote-add --system --if-not-exists ${step%%:*} .*/${step%%:*}\.flatpakrepo\$" "$root/log"
	done
	# For every user is enough: no Flathub for one account beside it.
	if grep -q 'flatpak remote-add --user ' "$root/log"; then
		return 1
	fi
	grep -q '^apt-get .* install -y gnome-software gnome-software-plugin-flatpak$' "$root/log"
	grep -Fq "unattended-upgrades is back to the distribution's settings" <<<"$output"
	# The apt hook that converts the app catalogue's JPEG XL icons to PNG, and the script it runs.
	grep -q '^apt-get .* install -y libjxl-tools$' "$root/log"
	grep -Fq "App catalogue icons converted from JPEG XL to PNG" <<<"$output"
	[[ -x $fs/usr/local/libexec/linux-toolbox/png-catalog-icons ]]
	grep -Fq "$fs/usr/local/libexec/linux-toolbox/png-catalog-icons || true" \
		"$fs/etc/apt/apt.conf.d/60linux-toolbox-png-catalog-icons"
	rm "$fs/etc/apt/apt.conf.d/60linux-toolbox-png-catalog-icons"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software) == $'software\t50.3, JPEG XL icons not converted' ]]
	"${run[@]}" bash "$root/install-desktop.sh" software >/dev/null
	[[ $(ls "$fs/etc/apt/apt.conf.d") == $'50unattended-upgrades\n60linux-toolbox-png-catalog-icons' ]]
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software) == $'software\t50.3' ]]
	touch "$fs/etc/apt/apt.conf.d/51unattended-upgrades-vscode"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software) == $'software\t50.3, earlier update settings left' ]]
	# A second run removes it, and has nothing more to say about unattended-upgrades.
	"${run[@]}" bash "$root/install-desktop.sh" software >/dev/null
	output=$("${run[@]}" bash "$root/install-desktop.sh" software)
	[[ $output != *unattended-upgrades* &&
		$(ls "$fs/etc/apt/apt.conf.d") == $'50unattended-upgrades\n60linux-toolbox-png-catalog-icons' ]]
	# In a session where GTK still draws nothing for a JPEG XL icon, the conversion stays.
	output=$("${run[@]}" WAYLAND_DISPLAY=wayland-0 MOCK_GTK_JXL=fails bash "$root/install-desktop.sh" software)
	grep -Fq "App catalogue icons converted from JPEG XL to PNG" <<<"$output"
	[[ -e $fs/usr/local/libexec/linux-toolbox/png-catalog-icons ]]
	# Once GTK draws it, the status says so and the step removes the hook and its script; a second run is quiet.
	[[ $("${run[@]}" WAYLAND_DISPLAY=wayland-0 MOCK_GTK_JXL=draws bash "$root/install-desktop.sh" --status software) == $'software\t50.3, icon conversion no longer needed' ]]
	: >"$root/log"
	output=$("${run[@]}" WAYLAND_DISPLAY=wayland-0 MOCK_GTK_JXL=draws bash "$root/install-desktop.sh" software)
	grep -Fq "GTK draws JPEG XL icons: the icon conversion is removed" <<<"$output"
	[[ $(ls "$fs/etc/apt/apt.conf.d") == 50unattended-upgrades && ! -e $fs/usr/local/libexec/linux-toolbox/png-catalog-icons ]]
	if grep -q 'install -y libjxl-tools' "$root/log"; then
		return 1
	fi
	[[ $("${run[@]}" WAYLAND_DISPLAY=wayland-0 MOCK_GTK_JXL=draws bash "$root/install-desktop.sh" --status software) == $'software\t50.3' ]]
	output=$("${run[@]}" WAYLAND_DISPLAY=wayland-0 MOCK_GTK_JXL=draws bash "$root/install-desktop.sh" software)
	[[ $output != *'icon conversion'* ]]
	# Without the hook, while GTK still fails, the status asks for the step again.
	[[ $("${run[@]}" WAYLAND_DISPLAY=wayland-0 MOCK_GTK_JXL=fails bash "$root/install-desktop.sh" --status software) == $'software\t50.3, JPEG XL icons not converted' ]]
	# Without FlatPark the status asks for the step again.
	rm "$root/state.system-flatpark"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software) == $'software\t50.3, no FlatPark' ]]
	# The system part adds FlatPark back. The remotes for every user are all the status asks for: Flathub for
	# your account alone is not one of them, and the user part adds nothing.
	: >"$root/log"
	"${run[@]}" LINUX_TOOLBOX_PART=system bash "$root/install-desktop.sh" software >/dev/null
	[[ -e $root/state.system-flatpark && ! -e $root/state.user-flathub ]]
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software) == $'software\t50.3' ]]
	: >"$root/log"
	"${run[@]}" LINUX_TOOLBOX_PART=user bash "$root/install-desktop.sh" software software-next budslink >/dev/null
	if grep -Eq '^(apt-get|sudo|flatpak remote-add|flatpak install) ' "$root/log"; then
		return 1
	fi
	# BudsLink from Flathub for every user. Alone, it adds Flathub and FlatPark itself; a second run installs
	# nothing.
	rm "$root/state.system-flathub" "$root/state.system-flatpark"
	: >"$root/log"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status budslink) == $'budslink\tnot installed' ]]
	output=$("${run[@]}" bash "$root/install-desktop.sh" budslink)
	grep -Fq 'BudsLink 0.2.2' <<<"$output"
	grep -q '^flatpak remote-add --system --if-not-exists flathub ' "$root/log"
	grep -q '^flatpak remote-add --system --if-not-exists flatpark ' "$root/log"
	grep -Fqx 'flatpak install --system --noninteractive flathub io.github.maniacx.BudsLink' "$root/log"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status budslink) == $'budslink\t0.2.2' ]]
	: >"$root/log"
	output=$("${run[@]}" bash "$root/install-desktop.sh" budslink)
	grep -Fq 'BudsLink 0.2.2' <<<"$output"
	if grep -Eq '^flatpak (remote-add|install) ' "$root/log"; then
		return 1
	fi
	# Software Next from FlatPark for every user, in place of the GNOME Software .debs. PackageKit, which installs
	# its apt updates, is marked as installed by hand; Software Next goes in before the .debs are purged and pinned.
	pin="$fs/etc/apt/preferences.d/linux-toolbox-no-gnome-software.pref"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software-next) == $'software-next\tnot installed' ]]
	# Inside an OS installer's chroot, where Flatpak cannot unpack it, GNOME Software stays.
	: >"$root/log"
	output=$("${run[@]}" MOCK_CHROOT=1 LINUX_TOOLBOX_PART=system bash "$root/install-desktop.sh" software-next)
	grep -Fq 'Software Next is left for a run on the installed system' <<<"$output"
	if grep -Eq '^flatpak install | purge ' "$root/log" || [[ -e $pin ]]; then
		return 1
	fi
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software-next) == $'software-next\tnot installed' ]]
	sed -i '/^packagekit /d' "$root/state"
	: >"$root/log"
	output=$("${run[@]}" bash "$root/install-desktop.sh" software-next)
	grep -Fq 'Software Next 0.2.2 from FlatPark in place of GNOME Software' <<<"$output"
	grep -q '^apt-get .* install -y packagekit$' "$root/log"
	grep -Fqx 'apt-mark manual packagekit' "$root/log"
	installed=$(grep -nFx 'flatpak install --system --noninteractive flatpark org.gnome.Software' "$root/log" | cut -d: -f1)
	purged=$(grep -nE '^apt-get .* purge -y gnome-software gnome-software-plugin-flatpak$' "$root/log" | cut -d: -f1)
	((installed < purged))
	grep -Fqx 'Package: gnome-software gnome-software-common gnome-software-plugin-deb gnome-software-plugin-flatpak gnome-software-plugin-fwupd gnome-software-plugin-snap' "$pin"
	# The mock's apt does not remove what it purges: while the .debs are there, the status says so.
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software-next) == $'software-next\t0.2.2, GNOME Software .debs left' ]]
	sed -i '/^gnome-software/d' "$root/state"
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software-next) == $'software-next\t0.2.2' ]]
	# A second run installs and removes nothing.
	: >"$root/log"
	"${run[@]}" bash "$root/install-desktop.sh" software-next >/dev/null
	if grep -Eq '^flatpak install | purge ' "$root/log"; then
		return 1
	fi
	# GNOME Software's item then leaves the .debs out and keeps the remotes for Software Next.
	[[ $("${run[@]}" bash "$root/install-desktop.sh" --status software) == $'software\tSoftware Next' ]]
	: >"$root/log"
	output=$("${run[@]}" bash "$root/install-desktop.sh" software)
	grep -Fq 'Flathub and FlatPark for Software Next' <<<"$output"
	if grep -q 'install -y gnome-software' "$root/log"; then
		return 1
	fi
	pass 'Firefox: unreachable repository refused, language pack, sources alone, Snap profile, existing Mozilla source kept; LibreOffice; GNOME Software; BudsLink; Software Next'
}

test_desktop_status() {
	local root="$test_dir/desktop" output extension state run script theme
	mkdir -p "$root/bin" "$root/home"
	# The states read apt's pins and settings (the Software Next pin, for one), which this machine has once the
	# toolbox has run on it: the script runs from a copy that looks for them in the test folder.
	script="$root/install-desktop.sh"
	sed -e "s#/etc/apt/#$root/etc-apt/#g" -e "s#/etc/systemd/#$root/etc-systemd/#g" \
		-e "s#^local_extensions=#&$root#" desktop/install-desktop.sh >"$script"
	cp common/lib.sh "$root/"
	# The packages in MOCK_INSTALLED are installed, each at version 1:1.2.3-4ubuntu1.
	# Like dpkg-query -W, it takes several packages and prints a line for each it knows.
	cat >"$root/bin/dpkg-query" <<'EOF'
#!/usr/bin/env bash
found=1
for package; do
	[[ $package != -* && " $MOCK_INSTALLED " == *" $package "* ]] || continue
	found=0
	case $* in
	*Status*) echo 'install ok installed' ;;
	*Version*) echo '1:1.2.3-4ubuntu1' ;;
	esac
done
exit "$found"
EOF
	cat >"$root/bin/apt-get" <<'EOF'
#!/usr/bin/env bash
[[ $1 != -s ]] || printf 'Inst libfoo [1] (2 Ubuntu)\nInst libbar [1] (2 Ubuntu)\nConf libfoo\n'
EOF
	printf '#!/usr/bin/env bash\nexit 1\n' >"$root/bin/snap"
	# No Flatpak apps, whatever this machine has.
	printf '#!/usr/bin/env bash\n' >"$root/bin/flatpak"
	printf '#!/usr/bin/env bash\n' >"$root/bin/dpkg"
	printf '#!/usr/bin/env bash\necho "GNOME Shell 49.1"\n' >"$root/bin/gnome-shell"
	printf '#!/usr/bin/env bash\necho %q\n' "'Yaru'" >"$root/bin/gsettings"
	# dconf with its settings in $root/dconf, one "/full/path/key=value" a line, in place of the machine's own.
	# shellcheck disable=SC2016 # the stub's own $1 and $2, and awk's $0
	printf '#!/usr/bin/env bash\n[[ $1 == read ]] && awk -v key="$2=" %q %q\n' \
		'index($0, key) == 1 {print substr($0, length(key) + 1); exit}' "$root/dconf" >"$root/bin/dconf"
	: >"$root/dconf"
	# cloud-init's and the driver tool's own commands print what MOCK_CLOUD_ID and MOCK_DRIVERS hold, whatever
	# this machine has.
	# shellcheck disable=SC2016 # the stubs' own variables
	printf '#!/usr/bin/env bash\necho "${MOCK_CLOUD_ID:-}"\n' >"$root/bin/cloud-id"
	# shellcheck disable=SC2016
	printf '#!/usr/bin/env bash\n[[ $1 == list ]] && printf %%s "${MOCK_DRIVERS:-}"\n' >"$root/bin/ubuntu-drivers"
	chmod +x "$root/bin/"*
	output=$(MOCK_INSTALLED='code libreoffice-core libreoffice-writer libreoffice-calc gnome-software ubuntu-session apport yelp update-manager' PATH="$root/bin:$PATH" HOME="$root/home" \
		bash "$script" --status)
	diff -u - <(printf '%s\t%s\n' upgrade '2 to upgrade' firefox 'not installed' vscode '1.2.3, no Claude extension' \
		claude-desktop 'not installed' chatgpt 'no repository' libreoffice '1.2.3, no impress' software-next 'not installed' software '1.2.3, no Flatpak plugin' budslink 'not installed' gnome 'Ubuntu session' extensions '4 to install' look 'not applied' \
		yaru 'Ubuntu has it' boot 'Debian only' updaters '1 packages to remove' debloat '2 packages to remove') \
		<<<"$output"
	# What an image's part installed for every user counts as much as your own: its extensions in
	# /usr/local/share, and its theme service in /etc/systemd/user once the theme is Adwaita.
	local shared="$root/usr/local/share/gnome-shell/extensions"
	mkdir -p "$shared/dhruva@narkagni" "$shared/appindicatorsupport@rgcjonas.gmail.com" "$shared/no-overview@fthx" \
		"$root/etc-systemd/user"
	: >"$root/etc-systemd/user/gtk3-theme-auto.service"
	output=$(MOCK_INSTALLED='' PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" --status gnome extensions look)
	[[ $output == $'gnome\tupstream\nextensions\t3 to install\nlook\tnot applied' ]]
	printf '#!/usr/bin/env bash\necho %q\n' "'Adwaita-dark'" >"$root/bin/gsettings"
	[[ $(PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" --status look) == $'look\tapplied' ]]
	printf '#!/usr/bin/env bash\necho %q\n' "'Yaru'" >"$root/bin/gsettings"
	rm -r "${root:?}/usr" "$root/etc-systemd"
	# Upstream GNOME once the Ubuntu session is gone and both extensions are in place.
	mkdir -p "$root/home/.local/share/gnome-shell/extensions/dhruva@narkagni" \
		"$root/home/.local/share/gnome-shell/extensions/appindicatorsupport@rgcjonas.gmail.com"
	output=$(MOCK_INSTALLED='' PATH="$root/bin:$PATH" HOME="$root/home" \
		bash "$script" --status libreoffice gnome debloat)
	[[ $output == $'libreoffice\tnot installed\ngnome\tupstream\ndebloat\tclean' ]]
	# The extensions step's are installed once their folders are there and dconf has every setting it applies.
	for extension in Bluetooth-Battery-Meter@maniacx.github.com hidetopbar@mathieu.bidon.ca no-overview@fthx \
		Vitals@CoreCoding.com; do
		mkdir -p "$root/home/.local/share/gnome-shell/extensions/$extension"
	done
	[[ $(PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" --status extensions) == $'extensions\tsettings differ' ]]
	sed -n '/^extension_settings=/,/^EOF$/p' desktop/install-desktop.sh | awk '
		/^\[.*\]$/ {dir = "/org/gnome/shell/extensions/" substr($0, 2, length($0) - 2) "/"; next}
		/=/ && dir != "" {print dir $0}' >"$root/dconf"
	[[ $(PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" --status extensions) == $'extensions\tsettings differ' ]]
	# The dock's Show Apps icon, the Ubuntu logo, is for Ubuntu: on another distribution nothing is missing.
	printf '%s\n' 'ID=debian' 'PRETTY_NAME="Debian GNU/Linux 13 (trixie)"' >"$root/os-release-debian"
	[[ $(LINUX_TOOLBOX_OS_RELEASE="$root/os-release-debian" PATH="$root/bin:$PATH" HOME="$root/home" \
		bash "$script" --status extensions) == $'extensions\tinstalled' ]]
	# On Ubuntu it is a path under the home, set apart from the rest.
	echo "/org/gnome/shell/extensions/dhruva/custom-grid-icon='$root/home/.local/share/icons/hicolor/scalable/places/ubuntu-logo-orange.svg'" >>"$root/dconf"
	grep -Fqx "/org/gnome/shell/extensions/dhruva/hide-mode='intelligent'" "$root/dconf"
	[[ $(PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" --status extensions) == $'extensions\tinstalled' ]]
	# One setting changed since.
	sed -i "s#/dhruva/hide-mode='intelligent'#/dhruva/hide-mode='none'#" "$root/dconf"
	[[ $(PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" --status extensions) == $'extensions\tsettings differ' ]]
	# The icon in the script is the one in desktop/, and Dhruva's settings there are the ones of its own export,
	# desktop/dhruva_config.json, as make dhruva writes them: writing them again changes nothing.
	diff -u desktop/ubuntu-logo-orange.svg <(sed -n '/^dhruva_logo_svg=/,/^EOF$/p' desktop/install-desktop.sh | sed '1,2d;$d')
	cp desktop/install-desktop.sh "$root/rewritten.sh"
	bash desktop/dhruva-settings desktop/dhruva_config.json "$root/rewritten.sh"
	diff -u desktop/install-desktop.sh "$root/rewritten.sh"
	# The same with a decimal comma in the number format, where this machine has such a locale: awk would read
	# 1.4 as 1.
	if grep -qix 'pt_PT\.utf-\?8' < <(locale -a 2>/dev/null); then
		LC_NUMERIC=pt_PT.UTF-8 bash desktop/dhruva-settings desktop/dhruva_config.json "$root/rewritten.sh"
		diff -u desktop/install-desktop.sh "$root/rewritten.sh"
	fi
	jq -e '.settings["custom-grid-icon"] | endswith("/.local/share/icons/hicolor/scalable/places/ubuntu-logo-orange.svg")' \
		desktop/dhruva_config.json >/dev/null
	# make dhruva writes each kind of setting as dconf prints it, and leaves out the defaults, Dhruva's records
	# and the icon's path: a whole number, fractions, a string with a quote in it, lists.
	jq -n '{settings: {"icon-size": 46, "border-radius": 18, "blur-intensity": 9, "blur-vibrancy": 2, "hover-zoom-factor": 1.4,
		"hover-zoom": true, "dock-theme": "ash", "panel-date-format": "it\u0027s", "tray-order": ["a", "b"],
		"start-menu-pinned": [], "custom-grid-icon": "/home/me/logo.svg", "settings-version": "1",
		"settings-defaults": ({"icon-size": "32", "border-radius": "18", "blur-intensity": "40.0", "blur-vibrancy": "2.0",
			"hover-zoom-factor": "2.0", "hover-zoom": "false", "dock-theme": "\u0027default\u0027",
			"panel-date-format": "\u0027%d\u0027", "tray-order": "@as []", "start-menu-pinned": "@as []",
			"custom-grid-icon": "\u0027\u0027"} | tojson)}}' >"$root/export.json"
	printf '%s\n' 'before' '[dhruva]' 'old=1' '' '[appindicator]' 'icon-size=0' >"$root/rewritten.sh"
	bash desktop/dhruva-settings "$root/export.json" "$root/rewritten.sh"
	diff -u - "$root/rewritten.sh" <<-'EOF'
		before
		[dhruva]
		blur-intensity=9.0
		dock-theme='ash'
		hover-zoom=true
		hover-zoom-factor=1.3999999999999999
		icon-size=46
		panel-date-format="it's"
		tray-order=['a', 'b']

		[appindicator]
		icon-size=0
	EOF
	# An export with a setting whose default it does not record is refused, and so is a script with no [dhruva].
	jq '.settings["new-setting"] = 1' "$root/export.json" >"$root/newer.json"
	if output=$(bash desktop/dhruva-settings "$root/newer.json" "$root/rewritten.sh" 2>&1); then
		return 1
	fi
	[[ $output == *'no default recorded for new-setting: export again from Dhruva'*$'\n'"dhruva-settings: could not read Dhruva's settings in $root/newer.json" ]]
	if output=$(bash desktop/dhruva-settings "$root/export.json" "$root/dconf" 2>&1); then
		return 1
	fi
	[[ $output == "dhruva-settings: $root/dconf has no [dhruva] line" ]]
	# Ubuntu's updaters are removed only where GNOME Software shows the updates instead.
	output=$(MOCK_INSTALLED='update-manager' PATH="$root/bin:$PATH" HOME="$root/home" \
		bash "$script" --status updaters debloat)
	[[ $output == $'updaters\tkept: no GNOME Software\ndebloat\tclean' ]]
	# Both remove what Ubuntu adds to a desktop: on another distribution they say so, whatever is installed,
	# and change nothing.
	printf '%s\n' 'ID=debian' 'PRETTY_NAME="Debian GNU/Linux 13 (trixie)"' >"$root/os-release"
	output=$(MOCK_INSTALLED='gnome-software update-manager yelp apport' LINUX_TOOLBOX_OS_RELEASE="$root/os-release" \
		PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" --status updaters debloat)
	[[ $output == $'updaters\tUbuntu only\ndebloat\tUbuntu only' ]]
	: >"$root/sudo-log"
	printf '#!/usr/bin/env bash\necho "$*" >>%q\n' "$root/sudo-log" >"$root/bin/sudo"
	chmod +x "$root/bin/sudo"
	output=$(MOCK_INSTALLED='curl gnome-software update-manager yelp apport' LINUX_TOOLBOX_OS_RELEASE="$root/os-release" \
		PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" updaters debloat)
	grep -Fq 'The updater cleanup is for Ubuntu; nothing to change on Debian GNU/Linux 13 (trixie)' <<<"$output"
	grep -Fq 'The desktop cleanup is for Ubuntu; nothing to change on Debian GNU/Linux 13 (trixie)' <<<"$output"
	[[ ! -s $root/sudo-log ]]
	# The boot screen is Debian's: its state reads Plymouth's theme and the GRUB settings in place of /etc/default.
	# shellcheck disable=SC2016 # the stub's own variable
	printf '#!/usr/bin/env bash\necho "${MOCK_THEME:-ceratopsian}"\n' >"$root/bin/plymouth-set-default-theme"
	chmod +x "$root/bin/plymouth-set-default-theme"
	mkdir -p "$root/etc-default/grub.d"
	run=(env LINUX_TOOLBOX_OS_RELEASE="$root/os-release" LINUX_TOOLBOX_DEFAULT_DIR="$root/etc-default"
		LINUX_TOOLBOX_PLYMOUTH_THEMES="$root/no-themes" PATH="$root/bin:$PATH" HOME="$root/home")
	[[ $("${run[@]}" bash "$script" --status boot) == $'boot\tno logo, no GRUB' ]]
	echo 'GRUB_TIMEOUT=5' >"$root/etc-default/grub"
	[[ $("${run[@]}" bash "$script" --status boot) == $'boot\tno logo, menu shown' ]]
	sed -n '/^grub_boot_settings=/,/^EOF$/p' desktop/install-desktop.sh | sed '1,2d;$d' \
		>"$root/etc-default/grub.d/linux-toolbox-boot.cfg"
	[[ $("${run[@]}" MOCK_THEME=bgrt bash "$script" --status boot) == $'boot\tlogo, menu hidden' ]]
	# Read by /bin/sh, as grub-mkconfig reads them: the kernel options, and no picture behind GRUB (Debian's blue
	# one shows between the hidden menu and the logo) unless you chose one yourself.
	# shellcheck disable=SC2016
	[[ $(sh -c '. "$1"; echo "${GRUB_BACKGROUND+set}:$GRUB_BACKGROUND:$GRUB_CMDLINE_LINUX_DEFAULT"' -- \
		"$root/etc-default/grub.d/linux-toolbox-boot.cfg") == 'set::quiet splash loglevel=3' ]]
	# shellcheck disable=SC2016
	[[ $(GRUB_BACKGROUND=/boot/mine.png sh -c '. "$1"; echo "$GRUB_BACKGROUND"' -- \
		"$root/etc-default/grub.d/linux-toolbox-boot.cfg") == /boot/mine.png ]]
	# A settings file that differs from the step's counts as not done.
	echo 'GRUB_TIMEOUT=0' >>"$root/etc-default/grub.d/linux-toolbox-boot.cfg"
	[[ $("${run[@]}" MOCK_THEME=bgrt bash "$script" --status boot) == $'boot\tlogo, menu shown' ]]
	# The step sets the theme, writes the GRUB settings and updates GRUB, as root.
	rm "$root/etc-default/grub.d/linux-toolbox-boot.cfg"
	output=$("${run[@]}" MOCK_INSTALLED='curl plymouth plymouth-themes' bash "$script" boot)
	grep -Fq 'GRUB menu hidden: press Esc while the system starts to see it' <<<"$output"
	diff -u - "$root/sudo-log" <<EOF
plymouth-set-default-theme -R bgrt
install -d -m 755 $root/etc-default/grub.d
tee $root/etc-default/grub.d/linux-toolbox-boot.cfg
update-grub
EOF
	# A theme of your own, which is in no package, stays set and counts as done. One from a package gives way to
	# bgrt, and so does a link to one, as Debian's debian-theme is, and a theme whose files are gone.
	mkdir -p "$root/plymouth-themes/mine" "$root/plymouth-themes/packaged"
	touch "$root/plymouth-themes/mine/mine.plymouth" "$root/plymouth-themes/packaged/packaged.plymouth"
	touch "$root/plymouth-themes/packaged/linked.plymouth"
	ln -s packaged "$root/plymouth-themes/linked"
	# shellcheck disable=SC2016 # the stub's own $1 and $2
	printf '#!/usr/bin/env bash\n[[ $1 != -S || $2 == */packaged/* ]]\n' >"$root/bin/dpkg"
	run+=(LINUX_TOOLBOX_PLYMOUTH_THEMES="$root/plymouth-themes" MOCK_INSTALLED='curl plymouth plymouth-themes')
	: >"$root/sudo-log"
	[[ $("${run[@]}" MOCK_THEME=mine bash "$script" --status boot) == $'boot\tlogo, '* ]]
	output=$("${run[@]}" MOCK_THEME=mine bash "$script" boot)
	if grep -q '^plymouth-set-default-theme' "$root/sudo-log"; then return 1; fi
	for theme in packaged linked gone; do
		: >"$root/sudo-log"
		[[ $("${run[@]}" MOCK_THEME="$theme" bash "$script" --status boot) == $'boot\tno logo, '* ]]
		output=$("${run[@]}" MOCK_THEME="$theme" bash "$script" boot)
		grep -Fq "Boot screen set to the maker's logo" <<<"$output"
		[[ $(head -n 1 "$root/sudo-log") == 'plymouth-set-default-theme -R bgrt' ]]
	done
	printf '#!/usr/bin/env bash\n' >"$root/bin/dpkg"
	# Without GRUB only the logo is set.
	rm "$root/etc-default/grub"
	: >"$root/sudo-log"
	output=$("${run[@]}" MOCK_INSTALLED='curl plymouth plymouth-themes' MOCK_THEME=bgrt bash "$script" boot)
	grep -Fq 'GRUB does not start this system: add splash to the kernel options for the logo to show' <<<"$output"
	[[ ! -s $root/sudo-log ]]
	# Ubuntu has its own boot screen: the step changes nothing there.
	output=$(MOCK_INSTALLED='curl' PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" boot)
	grep -Fq 'The boot screen is for Debian; Ubuntu 26.10 has its own' <<<"$output"
	[[ ! -s $root/sudo-log ]]
	rm -f "$root/bin/sudo" "$root/bin/plymouth-set-default-theme"
	# Chinese input methods count as packages to remove, except on a Chinese system.
	output=$(MOCK_INSTALLED='yelp ibus-table libpinyin15' LANG=en_US.UTF-8 PATH="$root/bin:$PATH" HOME="$root/home" \
		env -u LC_ALL -u LC_MESSAGES bash "$script" --status debloat)
	[[ $output == $'debloat\t3 packages to remove' ]]
	output=$(MOCK_INSTALLED='yelp ibus-table libpinyin15' LANG=zh_TW.UTF-8 PATH="$root/bin:$PATH" HOME="$root/home" \
		env -u LC_ALL -u LC_MESSAGES bash "$script" --status debloat)
	[[ $output == $'debloat\t1 packages to remove' ]]
	# cloud-init goes where it found no datasource, and where it is switched off, as Ubuntu's desktop installer
	# leaves it after the first boot. Where it found one it provisions the machine, and stays.
	for state in none disabled; do
		output=$(MOCK_INSTALLED='cloud-init cloud-init-base' MOCK_CLOUD_ID=$state PATH="$root/bin:$PATH" HOME="$root/home" \
			bash "$script" --status debloat)
		[[ $output == $'debloat\t2 packages to remove' ]]
	done
	output=$(MOCK_INSTALLED='cloud-init cloud-init-base' MOCK_CLOUD_ID=aws PATH="$root/bin:$PATH" HOME="$root/home" \
		bash "$script" --status debloat)
	[[ $output == $'debloat\tclean' ]]
	# Ubuntu's driver tool goes where it has no driver for this hardware. It stays where it has one, and where
	# Software & Updates is installed, whose Additional Drivers tab it is.
	output=$(MOCK_INSTALLED='ubuntu-drivers-common' PATH="$root/bin:$PATH" HOME="$root/home" \
		bash "$script" --status debloat)
	[[ $output == $'debloat\t1 packages to remove' ]]
	output=$(MOCK_INSTALLED='ubuntu-drivers-common' MOCK_DRIVERS='nvidia-driver-580' PATH="$root/bin:$PATH" HOME="$root/home" \
		bash "$script" --status debloat)
	[[ $output == $'debloat\tclean' ]]
	output=$(MOCK_INSTALLED='ubuntu-drivers-common software-properties-gtk' PATH="$root/bin:$PATH" HOME="$root/home" \
		bash "$script" --status debloat)
	[[ $output == $'debloat\tclean' ]]
	# A misspelt step changes nothing and names the steps there are.
	if output=$(PATH="$root/bin:$PATH" HOME="$root/home" bash "$script" firefx 2>&1); then
		return 1
	fi
	grep -Fq 'Unknown step: firefx (steps: upgrade firefox vscode claude-desktop chatgpt libreoffice software-next software budslink gnome extensions look yaru boot updaters debloat)' <<<"$output"
	pass 'desktop: step states, unknown step refused'
}

# The fixes to Dhruva that the desktop script carries, from their first "fix:" line to the last diff's end.
dhruva_fixes() {
	sed -n "/^done <<'DHRUVA_FIXES'\$/,/^DHRUVA_FIXES\$/p" desktop/install-desktop.sh | sed '1d;$d'
}

# Write, into a folder, Dhruva as extensions.gnome.org ships it: of each fix, the lines it finds there.
dhruva_release() {
	dhruva_fixes | awk -v dir="$1" '
		/^\+\+\+ b\// { file = dir "/" substr($0, 7); system("mkdir -p \"$(dirname \"" file "\")\""); next }
		/^@@/ { body = 1; next }
		/^(fix: |diff |index |--- )/ { body = 0; next }
		body && !/^\+/ { print substr($0, 2) >>file }'
}

test_dhruva_fixes_check() {
	local root="$test_dir/dhruva-fixes" release output number run
	release="$root/release"
	mkdir -p "$root/bin" "$root/prs" "$release"
	dhruva_release "$release"
	echo '{"version": 40, "version-name": "5.2.2"}' >"$release/metadata.json"
	# GitHub's answers are in MOCK_PRS: a pull request's state in <number>.state, its diff in <number>.diff.
	cat >"$root/bin/gh" <<'EOF'
#!/usr/bin/env bash
[[ $1 == pr && $4 == -R && $5 == NarkAgni/dhruva ]] || exit 1
case $2 in
view) cat "$MOCK_PRS/$3.state" ;;
diff) cat "$MOCK_PRS/$3.diff" ;;
*) exit 1 ;;
esac
EOF
	chmod +x "$root/bin/gh"
	# Each pull request as GitHub has it: open, and with the diff the script carries. GitHub's diff has a space
	# on a line of context that is empty; the script's copy has none, so no editor can take it away.
	for number in 171 173 174; do
		echo OPEN >"$root/prs/$number.state"
		dhruva_fixes | awk -v number="$number" '/^fix: / { body = index($0, "(pull request " number ")") > 0; next } body' |
			sed 's/^$/ /' >"$root/prs/$number.diff"
		[[ -s $root/prs/$number.diff ]]
	done
	run=(env MOCK_PRS="$root/prs" PATH="$root/bin:$PATH" bash desktop/dhruva-fixes "$release")
	output=$("${run[@]}")
	[[ $(grep -c '^keep ' <<<"$output") == 3 && $(wc -l <<<"$output") == 3 ]]
	grep -Fqx "keep    Empty Trash in the Recycle Bin's right-click menu (pull request 171): open, and not in Dhruva 5.2.2" <<<"$output"
	# A merged pull request stays until a release of Dhruva has its fix: that release is what the installer gets.
	echo MERGED >"$root/prs/173.state"
	output=$("${run[@]}")
	grep -Fqx 'keep    sharp icons while hover zoom is on (pull request 173): merged, and not in Dhruva 5.2.2 yet' <<<"$output"
	# What ends the check with an error: a fix that the release has, a pull request whose diff is no longer the
	# script's, and one that was closed without a merge.
	patch -d "$release" -p1 -s --no-backup-if-mismatch <"$root/prs/171.diff"
	echo '+// one more line' >>"$root/prs/173.diff"
	echo CLOSED >"$root/prs/174.state"
	if output=$("${run[@]}" 2>&1); then
		return 1
	fi
	grep -Fqx "remove  Empty Trash in the Recycle Bin's right-click menu (pull request 171): Dhruva 5.2.2 has it" <<<"$output"
	grep -Fqx 'update  sharp icons while hover zoom is on (pull request 173): its diff changed since it was copied' <<<"$output"
	grep -Fqx 'look    scroll volume on the Music Pill (pull request 174): closed without a merge' <<<"$output"
	grep -Fqx 'dhruva-fixes: 3 of the 3 fixes in desktop/install-desktop.sh need a change' <<<"$output"
	# A release that changed the lines of a fix: the installer would leave that fix out.
	echo 'if (isTrash(this.app)) attachTrashActions(this);' >"$release/src/ui/context-menu/AppContextMenu.js"
	if output=$("${run[@]}" 2>&1); then
		return 1
	fi
	grep -Fqx "look    Empty Trash in the Recycle Bin's right-click menu (pull request 171): does not fit Dhruva 5.2.2" <<<"$output"
	pass 'Dhruva fixes: release check keeps, removes and flags'
}

test_desktop_ubuntu_leftovers() {
	local root="$test_dir/leftovers" fs extensions override run command output pin debian
	fs="$root/fs" extensions="$root/home/.local/share/gnome-shell/extensions"
	override="$fs/usr/share/glib-2.0/schemas/20_ubuntu-desktop-installer-wm.gschema.override"
	mkdir -p "$root/bin" "$fs/etc" "${override%/*}" "$fs/usr/share/gnome-shell/extensions/system@example.com" \
		"$extensions/dhruva@narkagni" "$extensions/appindicatorsupport@rgcjonas.gmail.com"
	# GNOME's settings are in MOCK_SETTINGS, one "schema key=value" a line, and dconf's in MOCK_DCONF, one
	# "/path/key=value" a line. A setting that is not there reads as an empty list.
	cat >"$root/bin/mock" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >>"$MOCK_LOG"
drop() {
	grep -vF -- "$1" "$2" >"$2.new" || true
	mv "$2.new" "$2"
}
case ${0##*/} in
sudo) exec "$@" ;;
gnome-shell) echo 'GNOME Shell 50.1' ;;
dpkg-query) [[ " $MOCK_INSTALLED " == *" ${!#} "* ]] && echo 'install ok installed' ;;
rpm) [[ " ${MOCK_INSTALLED:-} " == *" ${!#} "* ]] || exit 1 ;;
# apt has a candidate for the packages in MOCK_AVAILABLE.
apt-cache) [[ $1 != policy || " ${MOCK_AVAILABLE:-} " != *" ${!#} "* ]] || echo '  Candidate: 1.0' ;;
# A laptop that Ubuntu's desktop installer set up: cloud-init switched off, and no virtual machine.
cloud-id) echo disabled ;;
systemd-detect-virt) echo none ;;
ubuntu-drivers) printf %s "${MOCK_DRIVERS:-}" ;;
gsettings)
	case $1 in
	get)
		awk -v key="$2 $3=" 'index($0, key) == 1 {print substr($0, length(key) + 1); found = 1}
			END {if (!found) print "@as []"}' "$MOCK_SETTINGS"
		;;
	set | reset)
		drop "$2 $3=" "$MOCK_SETTINGS"
		[[ $1 == reset ]] || echo "$2 $3=$4" >>"$MOCK_SETTINGS"
		;;
	esac
	;;
dconf)
	case $1 in
	# Like dconf list: the keys in a folder and, each once and with its slash, the folders in it.
	list)
		awk -v dir="$2" 'index($0, dir) == 1 {
			sub(/=.*/, "")
			rest = substr($0, length(dir) + 1)
			print index(rest, "/") ? substr(rest, 1, index(rest, "/")) : rest
		}' "$MOCK_DCONF" | sort -u
		;;
	reset) drop "$3" "$MOCK_DCONF" ;;
	esac
	;;
esac
EOF
	chmod +x "$root/bin/mock"
	for command in sudo gnome-shell dpkg-query gsettings dconf gdbus glib-compile-schemas apt-get apt-cache curl \
		cloud-id systemd-detect-virt ubuntu-drivers; do
		ln -s mock "$root/bin/$command"
	done
	sed -e "s#/etc/#$fs/etc/#g" -e "s#/var/#$fs/var/#g" -e "s#^installer_override=#&$fs#" \
		-e "s#^system_extensions=#&$fs#" -e "s#^local_extensions=#&$fs#" \
		desktop/install-desktop.sh >"$root/install-desktop.sh"
	cp common/lib.sh "$root/"
	run=(env -u LC_ALL -u LC_MESSAGES LANG=en_US.UTF-8 MOCK_LOG="$root/log" MOCK_SETTINGS="$root/settings"
		MOCK_DCONF="$root/dconf" PATH="$root/bin:$PATH" HOME="$root/home")

	# As the Ubuntu session leaves a machine: both lists name extensions that are gone, the installer's setting
	# clears Super+Up and Super+Down, and Tiling Assistant's settings are still there with GNOME's own tiling off.
	printf '%s\n' \
		"org.gnome.shell enabled-extensions=['gone@example.com', 'dhruva@narkagni', 'system@example.com', 'removed@example.com']" \
		"org.gnome.shell disabled-extensions=['old-dock@example.com']" \
		'org.gnome.mutter edge-tiling=false' \
		'org.gnome.mutter.keybindings toggle-tiled-left=@as []' \
		'org.gnome.mutter.keybindings toggle-tiled-right=@as []' >"$root/settings"
	# An extension's schema names the dconf folder its settings are in: Dhruva's own, and one that a package
	# installed for every user. The old dock has settings and no schema, as an extension that was removed; Vitals
	# has too, but its folder is one the extensions step fills, before Vitals is there.
	mkdir -p "$extensions/dhruva@narkagni/schemas"
	echo '<schema id="org.gnome.shell.extensions.dhruva" path="/org/gnome/shell/extensions/dhruva/">' \
		>"$extensions/dhruva@narkagni/schemas/org.gnome.shell.extensions.dhruva.gschema.xml"
	echo "<schema id='org.gnome.shell.extensions.system' path='/org/gnome/shell/extensions/system/'>" \
		>"${override%/*}/org.gnome.shell.extensions.system.gschema.xml"
	printf '%s\n' '/org/gnome/shell/extensions/tiling-assistant/last-version-installed=56' \
		"/org/gnome/shell/extensions/dhruva/hide-mode='intelligent'" \
		"/org/gnome/shell/extensions/old-dock/dock-position='BOTTOM'" \
		'/org/gnome/shell/extensions/old-dock/dash-max-icon-size=48' \
		'/org/gnome/shell/extensions/system/devices/phone/paired=true' \
		'/org/gnome/shell/extensions/vitals/show-gpu=true' \
		"/org/gnome/desktop/interface/accent-color='orange'" >"$root/dconf"
	echo '[org.gnome.desktop.wm.keybindings]' >"$override"
	"${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" gnome >/dev/null
	# The lists keep what is installed, for you or for every user.
	diff -u - <(sort "$root/settings") <<-'EOF'
		org.gnome.desktop.session session-name=gnome
		org.gnome.shell disabled-extensions=[]
		org.gnome.shell enabled-extensions=['dhruva@narkagni', 'system@example.com', 'appindicatorsupport@rgcjonas.gmail.com']
	EOF
	[[ ! -e $override ]]
	grep -Fqx "glib-compile-schemas ${override%/*}" "$root/log"
	# Of the extensions' settings, those of the ones that are gone go with them.
	diff -u - "$root/dconf" <<-'EOF'
		/org/gnome/shell/extensions/dhruva/hide-mode='intelligent'
		/org/gnome/shell/extensions/system/devices/phone/paired=true
		/org/gnome/shell/extensions/vitals/show-gpu=true
		/org/gnome/desktop/interface/accent-color='orange'
	EOF

	# Tiling Assistant's settings were the sign that it ran here. With them gone, tiling you switch off yourself
	# stays off, and nothing is left to remove.
	echo 'org.gnome.mutter edge-tiling=false' >>"$root/settings"
	: >"$root/log"
	"${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" gnome >/dev/null
	grep -Fqx 'org.gnome.mutter edge-tiling=false' "$root/settings"
	if grep -Eq '^(glib-compile-schemas|gsettings reset|dconf reset) ' "$root/log"; then
		return 1
	fi
	# A Tiling Assistant you installed yourself keeps GNOME's tiling off, and keeps its settings.
	mkdir -p "$extensions/tiling-assistant@leleat-on-github/schemas"
	echo '<schema id="org.gnome.shell.extensions.tiling-assistant" path="/org/gnome/shell/extensions/tiling-assistant/">' \
		>"$extensions/tiling-assistant@leleat-on-github/schemas/org.gnome.shell.extensions.tiling-assistant.gschema.xml"
	echo '/org/gnome/shell/extensions/tiling-assistant/last-version-installed=56' >>"$root/dconf"
	"${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" gnome >/dev/null
	grep -Fqx 'org.gnome.mutter edge-tiling=false' "$root/settings"
	grep -Fqx '/org/gnome/shell/extensions/tiling-assistant/last-version-installed=56' "$root/dconf"
	# With no schema to read at all, nothing tells which settings are in use: every folder stays.
	find "$root" -name '*.gschema.xml' -delete
	"${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" gnome >/dev/null
	grep -Fqx '/org/gnome/shell/extensions/system/devices/phone/paired=true' "$root/dconf"

	# The cleanup removes cloud-init, which the installer switched off, and Ubuntu's driver tool, asked as root
	# and with no driver for this hardware. Both are blocked from coming back.
	pin="$fs/etc/apt/preferences.d/linux-toolbox-no-telemetry.pref"
	: >"$root/log"
	"${run[@]}" MOCK_INSTALLED='cloud-init cloud-init-base ubuntu-drivers-common' \
		bash "$root/install-desktop.sh" debloat >/dev/null
	grep -Fqx 'sudo ubuntu-drivers list' "$root/log"
	grep -Eq '^apt-get .* purge -y cloud-init cloud-init-base ubuntu-drivers-common$' "$root/log"
	grep -Eq '^Package: .* cloud-init cloud-init-base ubuntu-drivers-common$' "$pin"
	# With a driver for this hardware, the tool that installs and updates it stays.
	: >"$root/log"
	output=$("${run[@]}" MOCK_INSTALLED='ubuntu-drivers-common' MOCK_DRIVERS='nvidia-driver-580' \
		bash "$root/install-desktop.sh" debloat)
	grep -Fq "Ubuntu's driver tool stays" <<<"$output"
	if grep -q 'ubuntu-drivers-common' "$pin" || grep -q '^apt-get .* purge ' "$root/log"; then
		return 1
	fi
	# The block on the Ubuntu session is Ubuntu's: there the gnome step writes it. Yaru is a theme and nothing
	# else: the look step leaves its packages installed, and takes away the block an earlier version wrote.
	pin="$fs/etc/apt/preferences.d"
	echo 'Package: yaru-theme-gtk yaru-theme-sound yaru-theme-gnome-shell' >"$pin/linux-toolbox-no-yaru.pref"
	: >"$root/log"
	output=$("${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli gnome-themes-extra yaru-theme-gtk yaru-theme-sound' \
		LINUX_TOOLBOX_PART=system bash "$root/install-desktop.sh" gnome look)
	grep -Fqx 'Package: gnome-shell-ubuntu-extensions ubuntu-session' "$pin/linux-toolbox-no-ubuntu-shell.pref"
	grep -Fq 'linux-toolbox-no-yaru.pref removed' <<<"$output"
	if [[ -e $pin/linux-toolbox-no-yaru.pref ]] || grep -q ' purge ' "$root/log"; then
		return 1
	fi
	# On Debian, which packages Yaru too, they write neither, and take away the two an earlier version wrote.
	echo 'Package: yaru-theme-gtk yaru-theme-sound yaru-theme-gnome-shell' >"$pin/linux-toolbox-no-yaru.pref"
	printf '%s\n' 'ID=debian' 'PRETTY_NAME="Debian GNU/Linux forky/sid"' >"$root/os-release"
	debian=("${run[@]}" LINUX_TOOLBOX_OS_RELEASE="$root/os-release" LINUX_TOOLBOX_PART=system
		MOCK_INSTALLED='gnome-session dconf-cli gnome-themes-extra' bash "$root/install-desktop.sh" gnome look)
	output=$("${debian[@]}")
	grep -Fq 'linux-toolbox-no-ubuntu-shell.pref removed' <<<"$output"
	grep -Fq 'linux-toolbox-no-yaru.pref removed' <<<"$output"
	[[ ! -e $pin/linux-toolbox-no-ubuntu-shell.pref && ! -e $pin/linux-toolbox-no-yaru.pref ]]
	# With no such pin, as after a new install, the steps remove nothing and say nothing of it.
	: >"$root/log"
	output=$("${debian[@]}")
	if grep -Fq '.pref' <<<"$output" || grep -Eq '^sudo (rm|tee|install) | purge ' "$root/log"; then
		return 1
	fi
	[[ ! -e $pin/linux-toolbox-no-ubuntu-shell.pref && ! -e $pin/linux-toolbox-no-yaru.pref ]]
	pass 'desktop: Ubuntu leftovers removed with the Ubuntu session'

	# The Yaru look, Ubuntu's icons and orange accent, is Ubuntu's own already: there the step changes nothing.
	local yaru debs='yaru-theme-icon yaru-theme-gtk yaru-theme-gnome-shell yaru-theme-sound'
	local rpms='yaru-icon-theme yaru-gtk3-theme yaru-gtk4-theme gnome-shell-theme-yaru yaru-sound-theme'
	: >"$root/yaru-settings"
	yaru=("${run[@]}" MOCK_SETTINGS="$root/yaru-settings")
	[[ $("${yaru[@]}" bash "$root/install-desktop.sh" --status yaru) == $'yaru\tUbuntu has it' ]]
	: >"$root/log"
	output=$("${yaru[@]}" MOCK_AVAILABLE="$debs" bash "$root/install-desktop.sh" yaru)
	grep -Fq "Yaru is Ubuntu's own look" <<<"$output"
	if grep -Eq '^(apt-get|gsettings set) ' "$root/log"; then
		return 1
	fi
	# On Debian the system part installs Yaru from Debian's own packages, the icons with the GTK theme, the Shell
	# theme and the sounds, and takes away the block an earlier version put on those. The user part sets the icons
	# and the accent, and nothing else. With no package yet, it leaves the settings alone.
	yaru+=(LINUX_TOOLBOX_OS_RELEASE="$root/os-release")
	echo 'Package: yaru-theme-gtk yaru-theme-sound yaru-theme-gnome-shell' >"$pin/linux-toolbox-no-yaru.pref"
	[[ $("${yaru[@]}" bash "$root/install-desktop.sh" --status yaru) == $'yaru\tnot installed' ]]
	"${yaru[@]}" MOCK_AVAILABLE="$debs" LINUX_TOOLBOX_PART=system bash "$root/install-desktop.sh" yaru >/dev/null
	grep -Eq "^apt-get .* install -y $debs\$" "$root/log"
	[[ ! -e $pin/linux-toolbox-no-yaru.pref ]]
	output=$("${yaru[@]}" LINUX_TOOLBOX_PART=user bash "$root/install-desktop.sh" yaru)
	grep -Fq 'yaru-theme-icon is not installed yet' <<<"$output"
	[[ ! -s $root/yaru-settings ]]
	# The icons alone, as an earlier run of this step left them: the three others are still to install.
	[[ $("${yaru[@]}" MOCK_INSTALLED=yaru-theme-icon bash "$root/install-desktop.sh" --status yaru) == $'yaru\t3 to install' ]]
	: >"$root/log"
	"${yaru[@]}" MOCK_INSTALLED=yaru-theme-icon MOCK_AVAILABLE="$debs" LINUX_TOOLBOX_PART=system \
		bash "$root/install-desktop.sh" yaru >/dev/null
	grep -Eq '^apt-get .* install -y yaru-theme-gtk yaru-theme-gnome-shell yaru-theme-sound$' "$root/log"
	[[ $("${yaru[@]}" MOCK_INSTALLED="$debs" bash "$root/install-desktop.sh" --status yaru) == $'yaru\tinstalled, not applied' ]]
	: >"$root/log"
	"${yaru[@]}" MOCK_INSTALLED="$debs" bash "$root/install-desktop.sh" yaru >/dev/null
	diff -u - "$root/yaru-settings" <<-'EOF'
		org.gnome.desktop.interface icon-theme=Yaru-dark
		org.gnome.desktop.interface accent-color=orange
	EOF
	if grep -q '^apt-get ' "$root/log"; then
		return 1
	fi
	# A Debian release without the package stops the step.
	if output=$("${yaru[@]}" bash "$root/install-desktop.sh" yaru 2>&1); then
		return 1
	fi
	grep -Fq 'has no yaru-theme-icon package' <<<"$output"
	# With dnf it is the one step that runs, from Fedora's packages: the others read "needs apt" and stop.
	printf '%s\n' 'ID=fedora' 'PRETTY_NAME="Fedora Linux 43"' >"$root/os-release"
	ln -s mock "$root/bin/dnf"
	ln -s mock "$root/bin/rpm"
	: >"$root/yaru-settings"
	[[ $("${yaru[@]}" bash "$root/install-desktop.sh" --status look yaru) == $'look\tneeds apt\nyaru\tnot installed' ]]
	: >"$root/log"
	"${yaru[@]}" LINUX_TOOLBOX_PART=system bash "$root/install-desktop.sh" yaru >/dev/null
	grep -Fqx "dnf install -y -q $rpms" "$root/log"
	"${yaru[@]}" MOCK_INSTALLED="$rpms" bash "$root/install-desktop.sh" yaru >/dev/null
	grep -Fqx 'org.gnome.desktop.interface icon-theme=Yaru-dark' "$root/yaru-settings"
	# gsettings prints a text value in quotes.
	echo "org.gnome.desktop.interface icon-theme='Yaru-dark'" >"$root/yaru-settings"
	[[ $("${yaru[@]}" MOCK_INSTALLED="$rpms" bash "$root/install-desktop.sh" --status yaru) == $'yaru\tapplied' ]]
	if output=$("${yaru[@]}" bash "$root/install-desktop.sh" look yaru 2>&1); then
		return 1
	fi
	grep -Fq 'with dnf, only its yaru step runs' <<<"$output"
	rm "$root/bin/dnf" "$root/bin/rpm"
	pass 'desktop: Yaru look on Debian and Fedora, left alone on Ubuntu'

	# Dhruva as extensions.gnome.org ships it: of each fix the script carries, the lines it finds there.
	local dhruva="$extensions/dhruva@narkagni" trash=src/ui/context-menu/AppContextMenu.js
	dhruva_release "$dhruva"
	[[ -s $dhruva/$trash ]]
	output=$("${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" --status gnome)
	[[ $output == $'gnome\tupstream, 3 Dhruva fixes to apply' ]]
	output=$("${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" gnome)
	[[ $(grep -c 'Dhruva fix applied: ' <<<"$output") == 3 ]]
	grep -Fq "appId === 'dhruva-sys-trash'" "$dhruva/$trash"
	grep -Fq 'Math.ceil(iconSize * actualMaxZoom * 2.0)' "$dhruva/src/ui/dock/DockItemBuilder.js"
	grep -Fq 'Math.ceil(gridIconSize * actualMaxZoom * 2.0)' "$dhruva/src/ui/modules/AppGridModule.js"
	grep -Fq 'Math.ceil(modIconSize * actualMaxZoom * 2.0)' "$dhruva/src/ui/modules/DockModules.js"
	grep -Fq "this._pendingVolumeStep = (this._pendingVolumeStep || 0) + step;" \
		"$dhruva/src/ui/modules/music/MusicPlayerService.js"
	# patch leaves nothing of its own beside the files.
	[[ -z $(find "$dhruva" -name '*.orig' -o -name '*.rej') ]]
	# A fix that is in, from this step or from a release of Dhruva that has it, is passed over without a word.
	output=$("${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" --status gnome)
	[[ $output == $'gnome\tupstream' ]]
	cp "$dhruva/$trash" "$root/trash.js"
	output=$("${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" gnome)
	if grep -qi ' fix ' <<<"$output"; then
		return 1
	fi
	cmp -s "$dhruva/$trash" "$root/trash.js"
	# A release of Dhruva that rewrote the lines of a fix keeps its own, and the step says which fix it left out.
	echo 'if (isTrash(this.app)) attachTrashActions(this);' >"$dhruva/$trash"
	output=$("${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" gnome)
	grep -Fq 'does not fit this release of Dhruva: Empty Trash' <<<"$output"
	[[ $(grep -ci ' fix ' <<<"$output") == 1 ]]
	[[ $(<"$dhruva/$trash") == 'if (isTrash(this.app)) attachTrashActions(this);' ]]
	output=$("${run[@]}" MOCK_INSTALLED='gnome-session dconf-cli' bash "$root/install-desktop.sh" --status gnome)
	[[ $output == $'gnome\tupstream' ]]
	pass 'desktop: Dhruva fixes from open pull requests applied'
}

test_node_installer() {
	local home="$test_dir/node" output path
	mkdir -p "$home/.nvm/versions/node/v24.20.0/bin"
	# A node already managed by nvm is not a foreign copy.
	printf '#!/usr/bin/env bash\necho v24.20.0\n' >"$home/.nvm/versions/node/v24.20.0/bin/node"
	chmod +x "$home/.nvm/versions/node/v24.20.0/bin/node"
	# A fake npm comes first on every PATH below, so no run touches the developer's real global packages.
	mkdir -p "$home/fake"
	# shellcheck disable=SC2016
	printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >>"$NVM_DIR/npm-calls"\n' >"$home/fake/npm"
	chmod +x "$home/fake/npm"
	path="$home/fake:$home/.nvm/versions/node/v24.20.0/bin:$PATH"
	cat >"$home/.nvm/nvm.sh" <<'EOF'
nvm() {
	printf '%s\n' "$*" >>"$NVM_DIR/calls"
	case $1 in
	install) echo 'hidden nvm output' ;;
	alias) ;;
	version) [[ $2 == default ]] && cat "$NVM_DIR/default-version" || echo 'v24.20.0' ;;
	version-remote) echo 'v24.20.0' ;;
	esac
}
EOF
	output=$(HOME="$home" NVM_DIR="$home/.nvm" PATH="$path" LINUX_TOOLBOX_NONINTERACTIVE=1 \
		bash common/install-node.sh 2>&1)
	[[ $output == *'Node.js v24.20.0 installed'* ]]
	[[ $(readlink "$home/.nvm/versions/node/current") == "$home/.nvm/versions/node/v24.20.0" ]]
	grep -Fqx 'alias default lts/*' "$home/.nvm/calls"
	# The new version is activated before global packages are copied or installed into it.
	grep -Fqx 'use v24.20.0' "$home/.nvm/calls"
	grep -Fqx 'install -g --no-fund --no-audit typescript typescript-language-server' "$home/.nvm/npm-calls"

	mkdir -p "$home/.nvm/alias" "$home/.nvm/versions/node/v22.1.0"
	echo 22 >"$home/.nvm/alias/default"
	echo v22.1.0 >"$home/.nvm/default-version"
	rm "$home/.nvm/calls"
	output=$(HOME="$home" NVM_DIR="$home/.nvm" PATH="$path" LINUX_TOOLBOX_NONINTERACTIVE=1 \
		bash common/install-node.sh 2>&1)
	grep -Fq 'Kept the nvm default 22' <<<"$output"
	if grep -Fq 'alias default' "$home/.nvm/calls"; then
		return 1
	fi
	# The link every shell uses follows the kept default, not the LTS just installed.
	[[ $(readlink "$home/.nvm/versions/node/current") == "$home/.nvm/versions/node/v22.1.0" ]]
	grep -Fq 'New shells keep Node.js v22.1.0, the nvm default' <<<"$output"
	grep -Fqx 'use v22.1.0' "$home/.nvm/calls"

	# A default already on the latest LTS line is left alone without asking.
	echo 24 >"$home/.nvm/alias/default"
	echo v24.1.0 >"$home/.nvm/default-version"
	rm "$home/.nvm/calls"
	output=$(HOME="$home" NVM_DIR="$home/.nvm" PATH="$path" LINUX_TOOLBOX_NONINTERACTIVE=1 \
		bash common/install-node.sh 2>&1)
	[[ $output != *'Kept the nvm default'* ]]
	if grep -Fq 'alias default' "$home/.nvm/calls"; then
		return 1
	fi
	echo 22 >"$home/.nvm/alias/default"
	echo v22.1.0 >"$home/.nvm/default-version"

	# A foreign Node.js is kept only when it has its own npx and is 22.20 or newer.
	mkdir -p "$home/system"
	for version in v24.0.0:none v18.19.1:npx v24.0.0:npx; do
		printf '#!/usr/bin/env bash\necho %s\n' "${version%:*}" >"$home/system/node"
		chmod +x "$home/system/node"
		rm -f "$home/system/npx" "$home/.nvm/calls"
		[[ ${version#*:} == none ]] || cp "$home/system/node" "$home/system/npx"
		output=$(HOME="$home" NVM_DIR="$home/.nvm" PATH="$home/fake:$home/system:$PATH" LINUX_TOOLBOX_NONINTERACTIVE=1 \
			bash common/install-node.sh 2>&1)
		if [[ $version == v24.0.0:npx ]]; then
			grep -Fq 'Kept the existing Node.js' <<<"$output"
		else
			grep -Fq 'install --lts' "$home/.nvm/calls"
		fi
	done
	pass 'Node: LTS install, nvm default, unusable Node replaced'
}

test_shell_env() {
	local home="$test_dir/shell-env" nvm_dir output expected
	nvm_dir="$home/.nvm"
	mkdir -p "$nvm_dir/versions/node/v24.1.0" "$nvm_dir/versions/node/v26.1.0"
	# The lines nvm's installer writes, after one of the user's own.
	# shellcheck disable=SC2016
	printf '%s\n' 'alias ll="ls -l"' '' 'export NVM_DIR="$HOME/.nvm"' \
		'[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm' \
		'[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion' \
		>"$home/.bashrc"
	# The file earlier versions wrote goes.
	mkdir -p "$home/.config/linux-toolbox"
	: >"$home/.config/linux-toolbox/env.sh"

	# Without a terminal nvm's lines are kept. The file is written as shell-env.sh holds it, and the
	# ~/.bashrc line is added once however often the setup runs.
	output=$(HOME="$home" LINUX_TOOLBOX_NONINTERACTIVE=1 bash common/install-shell-env.sh "$(<common/shell-env.sh)")
	grep -Fq "Kept nvm's start-up lines in $home/.bashrc" <<<"$output"
	grep -Fq 'Open a new terminal' <<<"$output"
	output=$(HOME="$home" LINUX_TOOLBOX_NONINTERACTIVE=1 bash common/install-shell-env.sh "$(<common/shell-env.sh)")
	[[ $output != *'Open a new terminal'* ]]
	diff -u common/shell-env.sh "$home/.config/linux-toolbox/bashrc"
	[[ $(grep -Fc 'linux-toolbox/bashrc' "$home/.bashrc") == 1 && ! -e $home/.config/linux-toolbox/env.sh ]]

	# An image's part writes the file for every user, read from /etc/bash.bashrc, and leaves your home folder alone.
	mkdir -p "$home/image/etc" "$home/empty"
	echo '# System-wide .bashrc file' >"$home/image/etc/bash.bashrc"
	for _ in 1 2; do
		HOME="$home/empty" LINUX_TOOLBOX_PART=image LINUX_TOOLBOX_IMAGE_ROOT="$home/image" LINUX_TOOLBOX_NONINTERACTIVE=1 \
			bash common/install-shell-env.sh "$(<common/shell-env.sh)" >/dev/null
	done
	diff -u common/shell-env.sh "$home/image/etc/linux-toolbox/bashrc"
	[[ $(grep -Fcx 'if [ -r /etc/linux-toolbox/bashrc ]; then . /etc/linux-toolbox/bashrc; fi' "$home/image/etc/bash.bashrc") == 1 ]]
	[[ $(head -n 1 "$home/image/etc/bash.bashrc") == '# System-wide .bashrc file' && -z $(ls -A "$home/empty") ]]

	# Answered yes, only nvm's lines go; the user's own stay.
	# shellcheck disable=SC2016
	output=$(printf 'y\n' | HOME="$home" SHELL=/bin/bash \
		SHELL_ENV_TEXT="$(<common/shell-env.sh)" timeout 20 script -qfec 'bash common/install-shell-env.sh "$SHELL_ENV_TEXT"' /dev/null)
	grep -Fq "Removed nvm's start-up lines from $home/.bashrc" <<<"$output"
	[[ $(<"$home/.bashrc") != *NVM_DIR* ]]
	# The file as it was is kept beside it.
	grep -Fq "Kept the previous $home/.bashrc as $home/.bashrc.bak" <<<"$output"
	grep -Fq 'NVM_DIR' "$home/.bashrc.bak"
	grep -Fqx 'alias ll="ls -l"' "$home/.bashrc"
	grep -Fq 'linux-toolbox/bashrc' "$home/.bashrc"

	# Read twice by a shell that is not interactive, the file puts each folder on PATH once and sets no history.
	# nvm loads on first use, and every nvm command moves the link to nvm's default; the second one shows the
	# wrapper is back after nvm replaced it.
	cat >"$nvm_dir/nvm.sh" <<'EOF'
nvm() {
	case $1 in
	alias) printf '%s\n' "$3" >"$NVM_DIR/alias-default" ;;
	version) printf 'v%s\n' "$(cat "$NVM_DIR/alias-default")" ;;
	esac
}
EOF
	ln -sfn "$nvm_dir/versions/node/v24.1.0" "$nvm_dir/versions/node/current"
	# shellcheck disable=SC2016
	output=$(env -i HOME="$home" PATH=/usr/bin:/bin bash -c '
		. "$HOME/.config/linux-toolbox/bashrc"
		. "$HOME/.config/linux-toolbox/bashrc"
		printf "%s\n" "$PATH" "${HISTFILESIZE-unset}"
		nvm alias default 26.1.0
		readlink "$NVM_DIR/versions/node/current"
		nvm alias default 24.1.0
		readlink "$NVM_DIR/versions/node/current"')
	diff -u <(printf '%s\n' \
		"$home/.local/bin:$nvm_dir/versions/node/current/bin:$home/go/bin:/usr/local/go/bin:/usr/bin:/bin" unset \
		"$nvm_dir/versions/node/v26.1.0" "$nvm_dir/versions/node/v24.1.0") <(printf '%s\n' "$output")

	# An interactive shell gets the history settings, with history -a added once however often the file is read,
	# and Starship only once the prompt item has written its settings. The fake starship marks it started.
	# The settings for every user are read from the test's own folder, not this machine's /etc: first none, then
	# those for every user, then your own.
	mkdir -p "$home/.local/bin" "$home/etc"
	printf '#!/bin/sh\necho starship_started=1\n' >"$home/.local/bin/starship"
	chmod +x "$home/.local/bin/starship"
	sed -i "s#/etc/linux-toolbox/starship.toml#$home/etc/starship.toml#" "$home/.config/linux-toolbox/bashrc"
	for expected in '50000|history -a||' "50000|history -a|$home/etc/starship.toml|1" \
		"50000|history -a|$home/.config/linux-toolbox/starship.toml|1"; do
		# shellcheck disable=SC2016
		output=$(env -i HOME="$home" PATH=/usr/bin:/bin bash --norc -ic '
			. "$HOME/.config/linux-toolbox/bashrc"
			. "$HOME/.config/linux-toolbox/bashrc"
			printf "%s|%s|%s|%s\n" "$HISTSIZE" "$PROMPT_COMMAND" "${STARSHIP_CONFIG-}" "${starship_started-}"' 2>/dev/null)
		[[ $output == "$expected" ]]
		if [[ -e $home/etc/starship.toml ]]; then
			: >"$home/.config/linux-toolbox/starship.toml"
		fi
		: >"$home/etc/starship.toml"
	done
	pass 'shell setup: one file for bash, nvm lines asked, nvm on first use, history, Starship'
}

test_dependency_output() (
	local output log="$test_dir/packages"
	# shellcheck source=common/install-dependencies.sh
	source common/install-dependencies.sh
	export pkg_manager=apt
	# shellcheck disable=SC2317,SC2329
	apt-get() {
		printf '%s\n' "${!#}" >>"$log"
		echo 'hidden package-manager output'
	}
	output=$(pkg_install git gh)
	grep -Fq 'Installing or updating git...' <<<"$output"
	grep -Fq 'git installed' <<<"$output"
	grep -Fq 'Installing or updating gh...' <<<"$output"
	grep -Fq 'gh installed' <<<"$output"
	if grep -Fq 'hidden package-manager output' <<<"$output"; then
		return 1
	fi
	diff -u <(printf '%s\n' git gh) "$log"

	# apt-get update waits while another apt holds the package lists lock.
	# shellcheck disable=SC2317,SC2329
	sleep() { :; }
	# shellcheck disable=SC2317,SC2329
	apt-get() {
		printf '%s\n' "$*" >>"$log.update"
		(($(wc -l <"$log.update") > 2)) || {
			echo 'E: Could not get lock /var/lib/apt/lists/lock' >&2
			return 100
		}
	}
	# The installation disc left as a source is switched off first; other sources stay as they are.
	mkdir -p "$test_dir/apt/sources.list.d"
	printf '%s\n' 'deb cdrom:[Debian DVD]/ forky main' 'deb http://deb.debian.org/debian/ forky main' \
		>"$test_dir/apt/sources.list"
	printf '%s\n' 'deb-src [arch=amd64] cdrom:[Debian DVD]/ forky main' >"$test_dir/apt/sources.list.d/disc.list"
	# shellcheck disable=SC2119 # as root: nothing goes in front of apt-get
	output=$(LINUX_TOOLBOX_APT_DIR="$test_dir/apt" apt_update 2>&1)
	[[ $(wc -l <"$log.update") == 3 ]]
	[[ $output == *'Switched off the installation disc'* ]]
	diff -u <(printf '%s\n' '# deb cdrom:[Debian DVD]/ forky main' 'deb http://deb.debian.org/debian/ forky main') \
		"$test_dir/apt/sources.list"
	diff -u <(printf '%s\n' '# deb-src [arch=amd64] cdrom:[Debian DVD]/ forky main') \
		"$test_dir/apt/sources.list.d/disc.list"
	# An image's part leaves the disc as it is: inside the installer, the toolbox's image installs from it.
	echo 'deb cdrom:[Debian DVD]/ forky main' >"$test_dir/apt/sources.list"
	# shellcheck disable=SC2119
	output=$(part=image LINUX_TOOLBOX_APT_DIR="$test_dir/apt" apt_update 2>&1)
	[[ $output != *'Switched off'* && $(<"$test_dir/apt/sources.list") == 'deb cdrom:[Debian DVD]/ forky main' ]]

	# Mint finds apt through ID_LIKE, and RHEL installs through dnf.
	# shellcheck disable=SC2317,SC2329
	rpm() { :; }
	# shellcheck disable=SC2317,SC2329
	dnf() { printf 'dnf %s\n' "$*" >>"$log"; }
	select_package_manager linuxmint 'ubuntu debian'
	[[ $pkg_manager == apt ]]
	select_package_manager rhel ''
	[[ $pkg_manager == dnf ]]
	pkg_install make >/dev/null
	[[ $(tail -n 1 "$log") == 'dnf install -y -q --best make' ]]

	# The GitHub CLI repository, with the system's settings folder moved into the test folder. The downloaded
	# keyring holds the keys in gpg_keys; the fake gpg exports the one it is asked for when it is among them.
	local fs="$test_dir/packages-fs" list keyring github_key gpg_keys rpm_status=0 gh_source
	list=$fs/etc/apt/sources.list.d/github-cli.sources
	keyring=$fs/etc/apt/keyrings/githubcli-archive-keyring.gpg
	# The source as the toolbox writes it: apt's current format.
	gh_source=$(printf '%s\n' 'Types: deb' 'URIs: https://cli.github.com/packages' 'Suites: stable' 'Components: main' \
		'Architectures: amd64' "Signed-By: $keyring")
	github_key=7F38BBB59D064DBCB3D84D725612B36462313325
	# As GitHub serves it: the expired key, then the one that signs. A third key stands for one that is not GitHub's.
	gpg_keys="2C6106201985B60E6C7AC87323F3D4EA75716059 $github_key 790BC7277767219C42C86F933B4FE6ACC0B21F32"
	mkdir -p "${list%/*}"
	printf '%s\n' 'Types: deb' 'URIs: https://cli.github.com/packages' 'Suites: old' 'Components: main' >"$list"
	# shellcheck source=common/install-dependencies.sh
	source <(sed "s#/etc/#$fs/etc/#g" common/install-dependencies.sh)
	# shellcheck disable=SC2317,SC2329
	curl() {
		if [[ " $* " == *' -o '* ]]; then echo keyring >"${!#}"; else echo '[gh-cli]'; fi
	}
	# shellcheck disable=SC2317,SC2329
	gpg() {
		[[ " $* " == *' --export '* && " $gpg_keys " == *" ${!#} "* ]] || return 0
		if [[ " $* " == *' --armor '* ]]; then echo "armored key ${!#}"; else echo "key ${!#}"; fi
	}
	# shellcheck disable=SC2317,SC2329
	dpkg() { echo amd64; }
	# shellcheck disable=SC2317,SC2329
	dpkg-query() { echo 'install ok installed'; }
	# shellcheck disable=SC2317,SC2329
	apt-get() { printf '%s\n' "$*" >>"$log.repo"; }
	# shellcheck disable=SC2317,SC2329
	rpm() {
		[[ $1 == --import ]] || return 0
		cat "${!#}" >>"$log.rpm"
		return "$rpm_status"
	}
	pkg_manager=apt
	# A source file with other content is kept when nobody can confirm.
	output=$(LINUX_TOOLBOX_NONINTERACTIVE=1 install_packages)
	grep -Fq 'Kept the existing GitHub CLI repository' <<<"$output"
	[[ $(<"$list") == *'Suites: old'* && ! -e $keyring ]]
	# After a yes, a keyring without GitHub's signing key stops the step before anything is written.
	# shellcheck disable=SC2317,SC2329
	confirm() { :; }
	if (gpg_keys='2C6106201985B60E6C7AC87323F3D4EA75716059 790BC7277767219C42C86F933B4FE6ACC0B21F32' &&
		install_packages) >"$log.refused" 2>&1; then
		return 1
	fi
	grep -Fq 'does not hold the GitHub CLI signing key the toolbox knows' "$log.refused"
	[[ $(<"$list") == *'Suites: old'* && ! -e $keyring && ! -e $list.bak ]]
	# With it, that key alone is installed, not the expired one or any other the keyring holds. The source is
	# replaced, and the one it replaces is kept beside it.
	output=$(install_packages)
	grep -Fq "Kept the previous $list as $list.bak" <<<"$output"
	[[ $(<"$list.bak") == *'Suites: old'* && $(<"$keyring") == "key $github_key" ]]
	[[ $(<"$list") == "$gh_source" ]]
	# The certificates are updated on every run, with the other packages.
	grep -q '^update ' "$log.repo"
	grep -q ' install .* ca-certificates$' "$log.repo"
	# Run again, the source is the toolbox's own: no second copy.
	rm "$list.bak"
	(install_packages) >/dev/null
	[[ ! -e $list.bak ]]
	# The same source as PackageKit rewrites it (a slash after the URL, a space at the end, a blank line) is the
	# toolbox's own too: nothing to confirm, no copy, and it is written back as the toolbox writes it.
	printf '%s\n' 'Types: deb' 'URIs: https://cli.github.com/packages/' 'Suites: stable ' 'Components: main' \
		'Architectures: amd64' "Signed-By: $keyring" '' >"$list"
	output=$(LINUX_TOOLBOX_NONINTERACTIVE=1 install_packages)
	[[ $output != *'Kept the existing GitHub CLI repository'* && ! -e $list.bak ]]
	[[ $(<"$list") == "$gh_source" ]]
	# A machine that has github-cli.list, the older format that GitHub's own instructions and earlier versions
	# of this script wrote, keeps it: the same repository in a second file makes apt warn at every update.
	rm "$list"
	echo "deb [arch=amd64 signed-by=$keyring] https://cli.github.com/packages stable main" >"${list%.sources}.list"
	output=$(add_gh_repository)
	grep -Fq 'Kept the GitHub CLI repository that is already configured' <<<"$output"
	[[ ! -e $list ]]
	rm "${list%.sources}.list"
	(add_gh_repository) >/dev/null
	# install.sh has the repository added alone first, with no packages. After its one update of apt's lists,
	# the install leaves the repository as it is and does not update them again.
	rm "$list" "$log.repo"
	(add_gh_repository) >/dev/null
	[[ -e $list && ! -e $log.repo ]]
	rm "$list"
	(LINUX_TOOLBOX_APT_FRESH=1 && install_packages) >/dev/null
	[[ ! -e $list ]]
	grep -q ' install .* gh$' "$log.repo"
	if grep -q '^update' "$log.repo"; then
		return 1
	fi
	# On dnf the same key goes to rpm, as text, before the repository file is written. When rpm refuses it,
	# the repository is still set up, and dnf imports the key itself.
	pkg_manager=dnf
	(install_packages) >/dev/null
	[[ $(<"$log.rpm") == "armored key $github_key" && $(<"$fs/etc/yum.repos.d/gh-cli.repo") == '[gh-cli]' ]]
	rm "$fs/etc/yum.repos.d/gh-cli.repo"
	output=$(rpm_status=1 && install_packages 2>&1)
	grep -Fq 'rpm did not import the GitHub CLI signing key' <<<"$output"
	[[ -e $fs/etc/yum.repos.d/gh-cli.repo ]]
	pass 'system packages: per-package report, apt lock wait, dnf, GitHub CLI key checked, replaced source kept'
)

test_go_installer() {
	local root="$test_dir/go" output path
	mkdir -p "$root/bin" "$root/go/bin" "$root/usr/bin" "$root/usr/local/bin" "$root/etc/profile.d"
	printf '#!/usr/bin/env bash\necho go1.2.3\n' >"$root/go/bin/go"
	chmod +x "$root/go/bin/go"
	printf 'go1.2.3\ntime 2026-01-01\n' >"$root/go/VERSION"
	tar -C "$root" -czf "$root/go.tar.gz" go
	cat >"$root/bin/curl" <<'EOF'
#!/usr/bin/env bash
case $* in
*VERSION*) printf 'go1.2.3\ntime 2026-01-01\n' ;;
*/go1.2.3.linux-*)
	echo download >>"$GO_TARBALL.log"
	cp "$GO_TARBALL" "${!#}"
	;;
*) exit 1 ;;
esac
EOF
	chmod +x "$root/bin/curl"
	# Run as a regular user with the system paths moved into the test directory.
	sed -e '/^require_root$/d' -e "s#/usr/#$root/usr/#g" -e "s#/etc/#$root/etc/#g" common/install-go.sh >"$root/install-go.sh"
	cp common/lib.sh "$root/"
	# Hide every real go on PATH. Link the other commands instead of dropping their directories, since go can share /usr/bin with bash.
	mkdir -p "$root/tools"
	while read -r dir; do
		for file in "$dir"/*; do
			if [[ -x $file && ${file##*/} != go ]]; then ln -s "$file" "$root/tools/" 2>/dev/null || :; fi
		done
	done < <(tr ':' '\n' <<<"$PATH")
	path="$root/bin:$root/tools"
	# The versioned layout earlier versions used is ours: it moves to /usr/local/go without a question.
	mkdir -p "$root/usr/local/go-versions/go1.0.0/bin"
	printf '#!/bin/sh\necho go1.0.0\n' >"$root/usr/local/go-versions/go1.0.0/bin/go"
	chmod +x "$root/usr/local/go-versions/go1.0.0/bin/go"
	ln -s "$root/usr/local/go-versions/go1.0.0" "$root/usr/local/go-versions/current"
	ln -s "$root/usr/local/go-versions/current/bin/go" "$root/usr/local/bin/go"
	# shellcheck disable=SC2016
	printf 'export PATH="%s/usr/local/go-versions/current/bin:$HOME/go/bin:$PATH"\n' "$root" >"$root/etc/profile.d/go.sh"
	output=$(GO_TARBALL="$root/go.tar.gz" PATH="$path" LINUX_TOOLBOX_NONINTERACTIVE=1 bash "$root/install-go.sh")
	[[ $output == *'Go 1.2.3 installed'* && $("$root/usr/local/bin/go") == go1.2.3 && ! -e $root/usr/local/go-versions ]]
	grep -Fq "$root/usr/local/go/bin" "$root/etc/profile.d/go.sh"
	# A re-run over its own install reports the version and downloads nothing.
	output=$(GO_TARBALL="$root/go.tar.gz" PATH="$path" LINUX_TOOLBOX_NONINTERACTIVE=1 bash "$root/install-go.sh")
	[[ $output == *'Go 1.2.3 is already up to date'* && $(wc -l <"$root/go.tar.gz.log") == 1 ]]
	# Without our profile line, a Go in /usr/local/go was installed by someone else and is kept.
	cp "$root/etc/profile.d/go.sh" "$root/profile"
	rm "$root/etc/profile.d/go.sh"
	output=$(GO_TARBALL="$root/go.tar.gz" PATH="$path" LINUX_TOOLBOX_NONINTERACTIVE=1 bash "$root/install-go.sh")
	grep -Fq 'Kept the existing Go setup' <<<"$output"
	[[ ! -e $root/etc/profile.d/go.sh ]]
	mv "$root/profile" "$root/etc/profile.d/go.sh"
	# A Go that the user installed is kept when nobody can confirm.
	printf '#!/bin/sh\n' >"$root/usr/bin/go"
	chmod +x "$root/usr/bin/go"
	rm "$root/usr/local/bin/go"
	output=$(GO_TARBALL="$root/go.tar.gz" PATH="$path" LINUX_TOOLBOX_NONINTERACTIVE=1 bash "$root/install-go.sh")
	grep -Fq 'Kept the existing Go setup' <<<"$output"
	[[ ! -e $root/usr/local/bin/go ]]
	# After a yes, a profile file with other content is replaced, and kept beside the new one.
	# shellcheck disable=SC2016
	echo 'export PATH=/opt/go/bin:$PATH' >"$root/etc/profile.d/go.sh"
	# shellcheck disable=SC2016
	output=$(printf 'y\n' | GO_TARBALL="$root/go.tar.gz" PATH="$path" GO_SCRIPT="$root/install-go.sh" \
		timeout 20 script -qfec 'bash "$GO_SCRIPT"' /dev/null)
	grep -Fq "Kept the previous $root/etc/profile.d/go.sh as $root/etc/profile.d/go.sh.bak" <<<"$output"
	grep -Fq '/opt/go/bin' "$root/etc/profile.d/go.sh.bak"
	grep -Fq "$root/usr/local/go/bin" "$root/etc/profile.d/go.sh"
	[[ $("$root/usr/local/bin/go") == go1.2.3 ]]
	pass 'Go: latest linked, user install kept, replaced profile file kept as .bak'
}

test_shell_tools() {
	local root="$test_dir/shell-tools" command status output
	mkdir -p "$root/bin" "$root/assets/sc/shellcheck-v1" "$root/assets/rg/ripgrep-1" "$root/assets/al"
	# Only the commands the script needs, so tools already on this machine are not found.
	for command in awk bash cat chmod dirname gzip install mkdir mktemp rm sha256sum tar; do
		ln -s "$(command -v "$command")" "$root/bin/$command"
	done
	printf '#!/usr/bin/env bash\necho x86_64\n' >"$root/bin/uname"
	cp "$(command -v jq)" "$root/assets/jq-linux-amd64"
	for command in sc/shellcheck-v1/shellcheck rg/ripgrep-1/rg al/actionlint shfmt_v1_linux_amd64; do
		printf '#!/bin/sh\necho %s\n' "${command##*/}" >"$root/assets/$command"
	done
	tar -czf "$root/assets/shellcheck-v1.linux.x86_64.tar.gz" -C "$root/assets/sc" shellcheck-v1
	tar -czf "$root/assets/ripgrep-1-x86_64-unknown-linux-musl.tar.gz" -C "$root/assets/rg" ripgrep-1
	tar -czf "$root/assets/actionlint_1_linux_amd64.tar.gz" -C "$root/assets/al" actionlint
	# Serves the assets above; MOCK_TAMPER names an asset whose bytes no longer match its checksum.
	cat >"$root/bin/curl" <<'EOF'
#!/usr/bin/env bash
out=/dev/stdout
while (($#)); do
	case $1 in
	-o) out=$2 && shift ;;
	-*) ;;
	*) url=$1 ;;
	esac
	shift
done
case $url in
*/sha256sum.txt) sha256sum "$MOCK_ASSETS/jq-linux-amd64" | awk '{ print $1 "  jq-linux-amd64" }' ;;
https://api.github.com/repos/*)
	case $url in
	*/shellcheck/*) asset=shellcheck-v1.linux.x86_64.tar.gz ;;
	*/ripgrep/*) asset=ripgrep-1-x86_64-unknown-linux-musl.tar.gz ;;
	*/sh/*) asset=shfmt_v1_linux_amd64 ;;
	*/actionlint/*) asset=actionlint_1_linux_amd64.tar.gz ;;
	esac
	digest=$(sha256sum "$MOCK_ASSETS/$asset")
	printf '{"assets": [{"name": "%s", "browser_download_url": "https://assets.test/%s", "digest": "sha256:%s"}]}\n' \
		"$asset" "$asset" "${digest%% *}"
	;;
*/jq-linux-amd64 | https://assets.test/*)
	cat "$MOCK_ASSETS/${url##*/}" >"$out"
	[[ ${url##*/} != "${MOCK_TAMPER:-}" ]] || echo tampered >>"$out"
	;;
*) exit 22 ;;
esac
EOF
	chmod +x "$root/bin/curl" "$root/bin/uname"
	# Earlier versions installed the tools in ~/.local/bin. Those copies count as the toolbox's own, with nobody to
	# ask, and go once the new ones are in place.
	mkdir -p "$root/home/.local/bin"
	printf '#!/bin/sh\necho old\n' | tee "$root/home/.local/bin/jq" >"$root/home/.local/bin/rg"
	chmod +x "$root/home/.local/bin/"*
	output=$(MOCK_ASSETS="$root/assets" LINUX_TOOLBOX_BIN_DIR="$root/out" LINUX_TOOLBOX_NONINTERACTIVE=1 \
		PATH="$root/bin:$root/home/.local/bin" HOME="$root/home" bash common/install-shell-tools.sh)
	for command in jq shellcheck rg shfmt actionlint; do
		[[ -x $root/out/$command ]]
	done
	[[ ! -e $root/home/.local/bin/jq && ! -e $root/home/.local/bin/rg ]]
	grep -Fq "Removed the old copy in $root/home/.local/bin/rg" <<<"$output"
	[[ $("$root/out/shfmt") == shfmt_v1_linux_amd64 ]]
	# A tool that is already installed elsewhere, as Ubuntu Desktop's jq is in /usr/bin, is kept: no question and
	# no second copy. The others still install.
	mkdir -p "$root/distro"
	printf '#!/bin/sh\necho distro\n' >"$root/distro/jq"
	chmod +x "$root/distro/jq"
	output=$(MOCK_ASSETS="$root/assets" LINUX_TOOLBOX_BIN_DIR="$root/beside" \
		PATH="$root/bin:$root/distro" HOME="$root/home" bash common/install-shell-tools.sh </dev/null)
	grep -Fq "jq is already installed at $root/distro/jq" <<<"$output"
	[[ ! -e $root/beside/jq && -x $root/beside/shfmt && $output != *'[?]'* ]]
	# A download that does not match its checksum stops the script and installs nothing.
	for command in jq-linux-amd64 shfmt_v1_linux_amd64; do
		status=0
		MOCK_ASSETS="$root/assets" MOCK_TAMPER=$command LINUX_TOOLBOX_BIN_DIR="$root/bad" \
			LINUX_TOOLBOX_NONINTERACTIVE=1 PATH="$root/bin" HOME="$root/home" \
			bash common/install-shell-tools.sh >/dev/null 2>&1 || status=$?
		[[ $status != 0 && ! -e $root/bad/${command%%[-_]*} ]]
	done
	pass 'shell tools: GitHub releases, checksum enforced'
}

test_ubuntu_cleanup() {
	local root="$test_dir/cleanup" fs command
	fs="$root/fs"
	mkdir -p "$root/bin" "$fs/etc/update-motd.d" "$fs/etc/apt/preferences.d" "$fs/etc/cloud" \
		"$fs/home/u/snap" "$fs/home/u/keep" "$fs/root/snap" "$fs/snap/core" "$fs/var/lib/snapd"
	touch "$fs/etc/update-motd.d/50-motd-news" "$fs/etc/update-motd.d/00-header"
	cat >"$root/bin/mock" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >>"$CLEANUP_LOG"
case ${0##*/} in
snap) [[ $1 != list ]] || printf '%s\n' Name core lxd snapd | grep -vxFf <(sed -n 's/^snap remove --purge //p' "$CLEANUP_LOG") ;;
dpkg-query)
	case ${!#} in
	ubuntu-wsl) echo 'install ok installed' ;;
	snapd | apport | multipath-tools | kdump-tools | landscape-common) echo installed ;;
	*) exit 1 ;;
	esac
	;;
apt-cache) printf '%s\n' ubuntu-wsl '  Depends: curl' ' |Depends: vim' '  Depends: nano' '  Depends: <editor>' '  Recommends: lsof' ;;
cloud-id) echo none ;;
esac
exit 0
EOF
	chmod +x "$root/bin/mock"
	for command in snap systemctl dpkg-query apt-cache apt-mark apt-get cloud-id; do
		ln -s mock "$root/bin/$command"
	done
	# Run as a regular user, with every system path moved into the test folder in one pass.
	sed -E -e '/^require_root$/d' -e "s#(^|[[:space:]\">(])/(etc|var|home|root|snap)\b#\1$fs/\2#g" \
		server/ubuntu-cleanup.sh >"$root/cleanup.sh"
	cp common/lib.sh "$root/"
	# A system path the rewrite missed would hit the real machine.
	if sed "s#$fs/##g" "$root/cleanup.sh" | grep -En '(^|[^[:alnum:]_}.-])/(etc|var|home|root|snap)\b'; then
		return 1
	fi
	CLEANUP_LOG="$root/log" PATH="$root/bin:$PATH" bash "$root/cleanup.sh" >/dev/null
	[[ -d $fs/home/u/keep && ! -e $fs/home/u/snap && ! -e $fs/root/snap && ! -e $fs/snap && ! -e $fs/var/lib/snapd ]]
	[[ -e $fs/etc/update-motd.d/00-header && ! -e $fs/etc/update-motd.d/50-motd-news ]]
	[[ $(grep -c '^snap remove' "$root/log") == 3 && $(grep '^snap remove' "$root/log" | tail -n 1) == 'snap remove --purge snapd' ]]
	grep -Fqx 'apt-mark manual curl vim nano' "$root/log"
	# Names dpkg does not know (gnome-software-plugin-snap here) are left out instead of failing the purge.
	grep -Fqx 'apt-get -o DPkg::Lock::Timeout=300 purge -y snapd apport multipath-tools kdump-tools landscape-common' "$root/log"
	[[ -e $fs/etc/apt/preferences.d/nosnap.pref && -e $fs/etc/cloud/cloud-init.disabled ]]
	pass 'Ubuntu cleanup: snap folders, WSL guard, snapd pin'
}

test_release_flow() {
	local root="$test_dir/release-flow" first second output make_config
	mkdir -p "$root/bin" "$root/home"
	# The fake gh installs the extension once; its setup-make writes a marker, asks for a new terminal
	# only on its first run, and replaces a file it did not write only after a yes on stdin.
	cat >"$root/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GH_LOG"
marker='# Written by gh release-flow setup-make, which replaces it on each run.'
targets=$HOME/.config/make/release-flow.mk
case $* in
'extension list') [[ ! -e $GH_LOG.installed ]] || printf 'gh release-flow\tmordilloSan/gh-release-flow\tabc\n' ;;
'extension install mordilloSan/gh-release-flow')
	: >"$GH_LOG.installed"
	echo 'hidden gh output'
	;;
'release-flow setup-make')
	if [[ -e $targets && $(head -n 1 "$targets") == "$marker" ]]; then
		echo 'OK: Make targets are up to date.'
		exit 0
	fi
	if [[ -e $targets ]]; then
		read -r answer || answer=''
		[[ $answer == y ]] || exit 1
	fi
	mkdir -p "${targets%/*}"
	echo "$marker" >"$targets"
	echo 'OK: Make targets installed. Open a new terminal to load them.'
	;;
*) echo 'hidden gh output' ;;
esac
EOF
	chmod +x "$root/bin/gh"
	make_config=$root/home/.config/make/release-flow.mk
	first=$(GH_LOG="$root/gh.log" PATH="$root/bin:$PATH" HOME="$root/home" bash common/install-release-flow.sh)
	second=$(GH_LOG="$root/gh.log" PATH="$root/bin:$PATH" HOME="$root/home" bash common/install-release-flow.sh)
	grep -Fq 'Open a new terminal' <<<"$first"
	[[ -z $second ]]
	if grep -Fq 'hidden gh output' <<<"$first"; then
		return 1
	fi
	[[ $(grep -Fxc 'release-flow setup-make' "$root/gh.log") == 2 ]]
	# An installed extension is upgraded: install --force would leave its checkout where it was.
	[[ $(grep -Fxc 'extension install mordilloSan/gh-release-flow' "$root/gh.log") == 1 ]]
	[[ $(grep -Fxc 'extension upgrade release-flow' "$root/gh.log") == 1 ]]
	# The targets this script wrote before setup-make existed are replaced without asking.
	printf '%s\n' '.PHONY: start-dev open-pr merge-release' '' 'start-dev open-pr merge-release:' \
		$'\t@gh release-flow "$@"' >"$make_config"
	GH_LOG="$root/gh.log" PATH="$root/bin:$PATH" HOME="$root/home" LINUX_TOOLBOX_NONINTERACTIVE=1 \
		bash common/install-release-flow.sh >/dev/null
	grep -Fq 'Written by gh release-flow setup-make' "$make_config"
	# A file with other content is kept, and setup-make is not run.
	printf 'custom:\n' >"$make_config"
	output=$(GH_LOG="$root/gh.log" PATH="$root/bin:$PATH" HOME="$root/home" \
		LINUX_TOOLBOX_NONINTERACTIVE=1 bash common/install-release-flow.sh)
	grep -Fq 'Kept the existing' <<<"$output"
	[[ $(<"$make_config") == custom: && $(grep -Fxc 'release-flow setup-make' "$root/gh.log") == 3 ]]
	# make cannot load files from a home with a space, so the targets are skipped with a notice.
	output=$(GH_LOG="$root/gh.log" PATH="$root/bin:$PATH" HOME="$root/my home" bash common/install-release-flow.sh)
	grep -Fq 'skipped the Make targets' <<<"$output"
	[[ ! -e "$root/my home/.config/make/release-flow.mk" ]]
	pass 'release-flow: extension, Make targets, custom file kept'
}

test_prompt_setup() {
	local root="$test_dir/prompt" home config command output status run
	home="$root/home"
	config="$home/.config/linux-toolbox"
	mkdir -p "$root/bin" "$root/assets/release" "$home"
	# Only the commands the script needs, so a Starship already on this machine is not found.
	for command in bash cat cut dirname grep gzip install mkdir mktemp mv rm sha256sum tar; do
		ln -s "$(command -v "$command")" "$root/bin/$command"
	done
	printf '#!/bin/sh\necho x86_64\n' >"$root/bin/uname"
	cat >"$root/bin/curl" <<'EOF'
#!/usr/bin/env bash
out=/dev/stdout
while (($#)); do
	case $1 in
	-o) out=$2 && shift ;;
	-*) ;;
	*) url=$1 ;;
	esac
	shift
done
asset=$MOCK_ASSETS/${url##*/}
case $url in
*.sha256) sha256sum "${asset%.sha256}" | cut -d ' ' -f 1 ;;
*)
	cat "$asset" >"$out"
	[[ -z ${MOCK_TAMPER:-} ]] || echo tampered >>"$out"
	;;
esac
EOF
	chmod +x "$root/bin/"{uname,curl}
	printf '#!/bin/sh\necho starship\n' >"$root/assets/release/starship"
	tar -czf "$root/assets/starship-x86_64-unknown-linux-musl.tar.gz" -C "$root/assets/release" starship
	run=(env MOCK_ASSETS="$root/assets" LINUX_TOOLBOX_BIN_DIR="$root/out" PATH="$root/bin" HOME="$home"
		LINUX_TOOLBOX_NONINTERACTIVE=1)

	# A fresh home: Starship checked and installed, and its settings written. Run again, there is nothing new to open.
	output=$("${run[@]}" bash common/install-prompt.sh)
	[[ $("$root/out/starship") == starship && -s $config/starship.toml ]]
	grep -Fq 'Open a new terminal' <<<"$output"
	output=$("${run[@]}" bash common/install-prompt.sh)
	[[ $output != *'Open a new terminal'* ]]

	# A download that does not match its checksum stops the script and installs nothing.
	status=0
	"${run[@]}" MOCK_TAMPER=1 LINUX_TOOLBOX_BIN_DIR="$root/bad" bash common/install-prompt.sh >/dev/null 2>&1 || status=$?
	[[ $status != 0 && ! -e $root/bad/starship ]]

	# An image's part writes the settings for every user, and none into a home folder (its downloads pass through
	# ~/.cache).
	mkdir "$root/empty"
	"${run[@]}" HOME="$root/empty" LINUX_TOOLBOX_PART=image LINUX_TOOLBOX_IMAGE_ROOT="$root/image" \
		bash common/install-prompt.sh >/dev/null
	cmp -s "$config/starship.toml" "$root/image/etc/linux-toolbox/starship.toml"
	[[ ! -e $root/empty/.config ]]
	pass 'prompt: Starship checked, its settings written, for you or for every user'
}

test_ai_tools() {
	local root="$test_dir/ai" output path dir shadow begin end claude_md settings hook status=0 skill skills
	mkdir -p "$root/bin" "$root/home"
	# Hide real agents: drop the developer's home directories, and replace any other
	# directory that holds one (the apt package puts claude in /usr/bin) with a copy without it.
	path="$root/bin"
	while IFS= read -r dir; do
		[[ -n $dir && $dir != "$HOME"/* ]] || continue
		if [[ -e $dir/claude || -e $dir/codex ]]; then
			shadow=$(mktemp -d "$root/path.XXXXXX")
			ln -s "$dir"/* "$shadow/"
			rm -f "$shadow/claude" "$shadow/codex"
			dir=$shadow
		fi
		path="$path:$dir"
	done < <(tr ':' '\n' <<<"$PATH")
	cat >"$root/bin/agent" <<'EOF'
#!/usr/bin/env bash
[[ $* != --version ]] || exec echo "${0##*/} 1.2.3"
printf '%s %s\n' "${0##*/}" "$*" >>"$AI_LOG"
EOF
	cat >"$root/bin/curl" <<'EOF'
#!/usr/bin/env bash
case $* in
*claude-code-releases/latest*) exec echo 1.2.3 ;;
*codex/channels/latest*) exec printf '{\n  "tag_name": "rust-v1.2.3"\n}\n' ;;
*keys/claude-code.asc*) exec touch "${@: -1}" ;;
*codeload.github.com/*)
	printf '%s\n' "$*" >>"$SKILLS_LOG"
	exec cp "$SKILLS_ARCHIVE" "${@: -1}"
	;;
*chatgpt.com/codex/install.sh*) command=codex ;;
*) exit 1 ;;
esac
printf '%s\n' "$command" >>"$INSTALLER_LOG"
mkdir -p "$HOME/.local/bin"
ln -sf "${0%/*}/agent" "$HOME/.local/bin/$command"
printf '%s\n' '#!/usr/bin/env bash' 'echo "hidden installer output"'
EOF
	# Claude Code comes from the apt repository: sudo only logs, and the package install puts claude on PATH.
	cat >"$root/bin/sudo" <<'EOF'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"$AI_LOG"
[[ $* != *' install -y -qq claude-code' ]] || ln -sf agent "${0%/*}/claude"
# The apt source it would install, kept for the test to read.
[[ $* != 'install -D -m 644 '*' /etc/apt/sources.list.d/claude-code.'* ]] || cp "$5" "$AI_LOG.source"
EOF
	cat >"$root/bin/gpg" <<'EOF'
#!/usr/bin/env bash
echo "fpr:::::::::${GPG_FINGERPRINT:-31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE}:"
EOF
	printf '#!/usr/bin/env bash\nexit 0\n' >"$root/bin/noop"
	chmod +x "$root/bin/agent" "$root/bin/curl" "$root/bin/gpg" "$root/bin/noop" "$root/bin/sudo"
	for command in actionlint apt-get bwrap dpkg rg shellcheck shfmt socat; do
		ln -s noop "$root/bin/$command"
	done
	# The installer edits Claude settings with jq, so the test needs the real one.
	ln -s "$(command -v jq)" "$root/bin/jq"
	# Every skill source downloads as this one archive, laid out as GitHub's: a top folder, then skills/NAME.
	# It holds one skill more than the setup installs, and the registry file the setup leaves out.
	skills=(better-accessibility better-colors better-interface better-layout better-typography better-ui
		better-writing break explain-interface interface-review variant find-skills context-handoff
		golang-concurrency golang-context golang-error-handling golang-lint golang-modernize golang-security
		golang-stretchr-testify golang-testing golang-troubleshooting)
	for skill in "${skills[@]}" unused; do
		mkdir -p "$root/archive/repo-main/skills/$skill"
		touch "$root/archive/repo-main/skills/$skill/SKILL.md" "$root/archive/repo-main/skills/$skill/metadata.json"
	done
	tar -czf "$root/skills.tar.gz" -C "$root/archive" repo-main
	export SKILLS_ARCHIVE="$root/skills.tar.gz"

	# --sources, which install.sh runs before its one update of apt's lists: no package manager and no skills.
	AI_LOG="$root/sources.log" SKILLS_LOG="$root/sources-skills.log" PATH="$path" HOME="$root/home" \
		bash common/install-ai-tools.sh --sources claude
	if grep -Fqs apt-get "$root/sources.log" || [[ -e $root/sources-skills.log ]]; then
		return 1
	fi

	output=$(AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh)
	for tool in 'bubblewrap and socat' 'Claude Code 1.2.3' 'Codex 1.2.3'; do
		grep -Fq "$tool installed" <<<"$output"
	done
	if grep -Eq 'hidden|Marketplace|████|Tip:' <<<"$output"; then
		return 1
	fi
	# Every skill source is an archive of a GitHub repository at a pinned commit, downloaded once.
	[[ $(wc -l <"$root/skills.log") == 4 ]]
	if grep -Eqv -- ' https://codeload\.github\.com/[^/ ]+/[^/ ]+/tar\.gz/[0-9a-f]{40} -o ' "$root/skills.log"; then
		return 1
	fi
	# Each skill is copied where Codex reads it and linked from Claude Code's folder; context-handoff is
	# for Codex alone. The lock file records each at its commit.
	for skill in "${skills[@]}"; do
		[[ -f $root/home/.agents/skills/$skill/SKILL.md && ! -e $root/home/.agents/skills/$skill/metadata.json ]]
		[[ $skill == context-handoff || -L $root/home/.claude/skills/$skill ]]
		[[ $skill == context-handoff || $root/home/.claude/skills/$skill/SKILL.md -ef $root/home/.agents/skills/$skill/SKILL.md ]]
		jq -e --arg skill "$skill" '.version == 3 and (.skills[$skill].ref | test("^[0-9a-f]{40}$"))' \
			"$root/home/.agents/.skill-lock.json" >/dev/null
	done
	[[ ! -e $root/home/.agents/skills/unused && ! -e $root/home/.claude/skills/context-handoff ]]
	grep -Fq 'sudo env apt-get -o DPkg::Lock::Timeout=300 install -y -qq claude-code' "$root/agents.log"
	# Its repository is added in apt's current format. A machine that already has the repository keeps its own.
	if ! grep -qsE '^[^#]*downloads\.claude\.ai/claude-code/' /etc/apt/sources.list /etc/apt/sources.list.d/* /etc/yum.repos.d/*; then
		grep -Eq '^sudo install -D -m 644 [^ ]+/source /etc/apt/sources\.list\.d/claude-code\.sources$' "$root/agents.log"
		diff -u <(printf '%s\n' 'Types: deb' 'URIs: https://downloads.claude.ai/claude-code/apt/latest' 'Suites: latest' \
			'Components: main' 'Signed-By: /etc/apt/keyrings/claude-code.asc') "$root/agents.log.source"
	fi
	grep -Fq 'claude plugin install gopls-lsp@claude-plugins-official --yes' "$root/agents.log"
	grep -Fq 'claude plugin install typescript-lsp@claude-plugins-official --yes' "$root/agents.log"
	grep -Fq 'claude plugin install superpowers@claude-plugins-official --yes' "$root/agents.log"
	grep -Fq 'claude plugin install frontend-design@claude-plugins-official --yes' "$root/agents.log"
	grep -Fq 'claude plugin install claude-code-setup@claude-plugins-official --yes' "$root/agents.log"
	[[ $(wc -l <"$root/home/.codex/AGENTS.md") == 15 ]]
	[[ $(wc -l <"$root/home/.claude/CLAUDE.md") == 15 ]]
	settings="$root/home/.claude/settings.json"
	[[ $(jq -c '[.permissions.deny, .permissions.ask, (.hooks.PreToolUse | length), (.hooks.PostToolUse | length)]' "$settings") == '[["Bash(git push:*)","Bash(git tag:*)","Bash(gh release create:*)"],["Bash(git commit:*)","Bash(gh pr merge:*)"],0,1]' ]]
	# Claude Code's own setting keeps Co-Authored-By out of commits and its footer out of pull requests.
	[[ $(jq -c '.attribution' "$settings") == '{"commit":"","pr":""}' ]]
	[[ $(jq -r '.env.CLAUDE_CODE_TMPDIR' "$settings") == "$root/home/.cache/claude-tmp" ]]
	# --status reads plugins from the file Claude Code keeps, which the fake does not write.
	status_of() { PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh --status "$@"; }
	[[ $(status_of) == 'to update: plugins' ]]
	mkdir -p "$root/home/.claude/plugins"
	jq -n '{plugins: ($ARGS.positional | map({key: "\(.)@claude-plugins-official", value: [{scope: "user"}]}) | from_entries)}' \
		--args gopls-lsp typescript-lsp superpowers frontend-design claude-code-setup >"$root/home/.claude/plugins/installed_plugins.json"
	[[ $(status_of) == current ]]
	# A skill at another commit, an edited rule and a removed setting are each reported, and nothing is changed.
	jq '.skills["golang-lint"].ref = "0000"' "$root/home/.agents/.skill-lock.json" >"$root/lock.json"
	mv "$root/lock.json" "$root/home/.agents/.skill-lock.json"
	sed -i 's/^- Never read, print, or commit secrets/- Never read secrets/' "$root/home/.claude/CLAUDE.md"
	jq 'del(.attribution.pr)' "$settings" >"$root/settings.json"
	mv "$root/settings.json" "$settings"
	output=$(find "$root/home" -type f -exec cksum {} +)
	[[ $(status_of) == 'to update: skills, guidance, guardrails' ]]
	[[ $(status_of codex) == 'to update: skills' ]]
	[[ $(LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE=1 status_of claude) == 'to update: skills' ]]
	[[ $(find "$root/home" -type f -exec cksum {} +) == "$output" ]]
	# The lint hook reports shell findings with exit 2 and stays quiet for clean or unrelated files.
	hook="$root/home/.claude/hooks/linux-toolbox-lint.sh"
	shellcheck "$hook"
	# shellcheck disable=SC2016
	printf '#!/bin/bash\necho $1\n' | tee "$root/bad" >"$root/notes.txt"
	# shellcheck disable=SC2016
	printf '#!/bin/bash\necho "$1"\n' >"$root/good.sh"
	jq -n --arg f "$root/bad" '{tool_input: {file_path: $f}}' | bash "$hook" 2>"$root/lint.err" || status=$?
	[[ $status == 2 ]]
	grep -Fq SC2086 "$root/lint.err"
	sed -i 1d "$root/notes.txt"
	for file in good.sh notes.txt; do
		jq -n --arg f "$root/$file" '{tool_input: {file_path: $f}}' | bash "$hook"
	done
	# Workflows go to actionlint: exit 1 means findings; its own errors stay quiet.
	mkdir -p "$root/repo/.github/workflows" "$root/lint-bin"
	: >"$root/repo/.github/workflows/ci.yml"
	# shellcheck disable=SC2016
	printf '#!/bin/sh\necho "ci.yml:1:1: finding"\nexit "$ACTIONLINT_STATUS"\n' >"$root/lint-bin/actionlint"
	chmod +x "$root/lint-bin/actionlint"
	status=0
	jq -n --arg f "$root/repo/.github/workflows/ci.yml" '{tool_input: {file_path: $f}}' |
		ACTIONLINT_STATUS=1 PATH="$root/lint-bin:$PATH" bash "$hook" 2>/dev/null || status=$?
	[[ $status == 2 ]]
	jq -n --arg f "$root/repo/.github/workflows/ci.yml" '{tool_input: {file_path: $f}}' |
		ACTIONLINT_STATUS=3 PATH="$root/lint-bin:$PATH" bash "$hook"
	# Settings that are not valid JSON are left alone.
	printf 'not json\n' >"$settings"
	output=$(AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh claude 2>&1)
	grep -Fq 'settings.json is not valid JSON; Claude Code settings left unchanged' <<<"$output"
	[[ $(<"$settings") == 'not json' ]]
	pass 'AI tools: theme, global install, guidance, settings'

	rm -rf "${root:?}/home" "$root/agents.log" "$root/skills.log" "$root/bin/claude"
	mkdir -p "$root/home/.claude"
	begin='<!-- linux-toolbox guidance: managed by install-ai-tools.sh, edits inside are replaced -->'
	end='<!-- end linux-toolbox guidance -->'
	claude_md="$root/home/.claude/CLAUDE.md"
	settings="$root/home/.claude/settings.json"
	printf '%s\n' '{"model": "opus", "env": {"CLAUDE_CODE_TMPDIR": "/mine"}, "permissions": {"deny": ["Bash(rm -rf:*)", "Bash(git push:*)"]},' \
		'"hooks": {"PreToolUse": [{"matcher": "Edit", "hooks": [{"type": "command", "command": "true"}]}]}}' >"$settings"
	# Own notes around a rule left loose by an older installer and an outdated managed block.
	printf '%s\n' '# My notes' \
		'- When spawning a subagent, name the exact files or line ranges and one deliverable; do quick lookups inline instead of delegating them.' \
		"$begin" '- stale rule' "$end" '# More notes' >"$claude_md"
	output=$(AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh claude)
	grep -Fq 'Claude Code 1.2.3 installed' <<<"$output"
	if grep -Eiq 'codex|context-handoff' - "$root/agents.log" "$root/skills.log" <<<"$output"; then
		return 1
	fi
	[[ -L $root/home/.claude/skills/find-skills && ! -e $root/home/.agents/skills/context-handoff ]]
	[[ ! -e $root/home/.codex ]]
	[[ $(head -n 1 "$claude_md") == '# My notes' && $(tail -n 1 "$claude_md") == '# More notes' ]]
	[[ $(grep -Fcx -- "$begin" "$claude_md") == 1 && $(grep -Fc 'When spawning a subagent' "$claude_md") == 1 ]]
	[[ $(wc -l <"$claude_md") == 17 ]]
	if grep -Fq 'stale rule' "$claude_md"; then
		return 1
	fi
	# A start marker without its end marker leaves the file untouched.
	mkdir -p "$root/home/.codex"
	printf '%s\n' "$begin" '- keep me' >"$root/home/.codex/AGENTS.md"
	AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh codex >/dev/null 2>&1
	rm -f "$root/installers.log"
	output=$(AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh claude codex 2>&1)
	grep -Fq 'AGENTS.md has a linux-toolbox start marker but no end marker' <<<"$output"
	[[ $(<"$root/home/.codex/AGENTS.md") == "$begin"$'\n- keep me' ]]
	# A start marker after the last end marker is unclosed too.
	printf '%s\n' "$begin" "$end" "$begin" '- keep me too' >"$root/home/.codex/AGENTS.md"
	AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh codex >/dev/null 2>&1
	grep -Fqx -- '- keep me too' "$root/home/.codex/AGENTS.md"
	# A file with Windows line endings keeps a single block and the user's notes, and is saved with LF.
	printf '%s\r\n' '# my notes' "$begin" '- old rule' "$end" >"$root/home/.codex/AGENTS.md"
	AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh codex >/dev/null 2>&1
	[[ $(grep -Fcx -- "$begin" "$root/home/.codex/AGENTS.md") == 1 && $(head -n 1 "$root/home/.codex/AGENTS.md") == '# my notes' ]]
	if grep -q $'\r' "$root/home/.codex/AGENTS.md"; then
		return 1
	fi
	printf '%s\n' "$begin" '- keep me' >"$root/home/.codex/AGENTS.md"
	[[ $(wc -l <"$claude_md") == 17 ]]
	grep -Fq 'Claude Code 1.2.3 is already up to date' <<<"$output"
	grep -Fq 'Codex 1.2.3 is already up to date' <<<"$output"
	if grep -Eq 'Installing or updating (Claude Code|Codex)' <<<"$output"; then
		return 1
	fi
	[[ ! -e $root/installers.log ]]
	# Own settings stay, rules are not duplicated, and repeated runs keep a single linux-toolbox hook.
	[[ $(jq -c '[.model, .env.CLAUDE_CODE_TMPDIR, .permissions.deny, (.hooks.PreToolUse | length), (.hooks.PostToolUse | length)]' "$settings") == '["opus","/mine",["Bash(rm -rf:*)","Bash(git push:*)","Bash(git tag:*)","Bash(gh release create:*)"],1,1]' ]]
	# A user hook inside our group, or with linux-toolbox in its path, survives a re-run;
	# the commit guard older versions installed is removed.
	jq '.hooks.PostToolUse[0].hooks += [{type: "command", command: "mine"}]
		| .hooks.PostToolUse += [{matcher: "Write", hooks: [{type: "command", command: "bash ~/linux-toolbox/mine.sh"}]}]
		| .hooks.PreToolUse += [{matcher: "Bash", hooks: [{type: "command", command: "echo linux-toolbox: commits carry no trailer; exit 2"}]}]' \
		"$settings" >"$root/settings.json"
	mv "$root/settings.json" "$settings"
	AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh claude >/dev/null
	[[ $(jq -c '[.hooks[][].hooks[].command | select(test("mine"))] | length' "$settings") == 2 ]]
	[[ $(jq -c '[.hooks[][].hooks[].command | select(test("lint\\.sh|linux-toolbox: commits"))] | length' "$settings") == 1 ]]
	# A Claude Code from the native installer is replaced by the package, even when it is up to date.
	rm -f "$root/bin/claude"
	mkdir -p "$root/home/.local/bin" "$root/home/.local/share/claude/versions"
	ln -s "$root/bin/agent" "$root/home/.local/share/claude/versions/1.2.3"
	ln -sf "$root/home/.local/share/claude/versions/1.2.3" "$root/home/.local/bin/claude"
	output=$(AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh claude)
	grep -Fq 'Removed the Claude Code copy from the native installer' <<<"$output"
	[[ ! -e $root/home/.local/bin/claude && ! -e $root/home/.local/share/claude && -x $root/bin/claude ]]
	# A signing key with another fingerprint stops the install before anything is configured.
	# A machine that already has the repository skips the key, so the check only runs without it.
	if ! grep -qsE '^[^#]*downloads\.claude\.ai/claude-code/' /etc/apt/sources.list /etc/apt/sources.list.d/* /etc/yum.repos.d/*; then
		rm -f "$root/bin/claude" "$root/agents.log"
		status=0
		output=$(GPG_FINGERPRINT=0000 AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
			PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh claude 2>&1) || status=$?
		[[ $status != 0 && ! -e $root/bin/claude ]]
		grep -Fq 'does not match its published fingerprint' <<<"$output"
		if grep -Fqs 'sudo' "$root/agents.log"; then
			return 1
		fi
	fi
	# The documented opt-out writes no guidance, settings or hook: the skills are all it puts in the agents' folders.
	rm -rf "${root:?}/home" "$root/bin/claude"
	AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE=1 \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh >/dev/null
	[[ $(ls -A "$root/home/.claude") == skills && ! -e $root/home/.codex ]]
	# --cli installs only the agents.
	rm -rf "${root:?}/home" "$root/bin/claude" "$root/agents.log" "$root/skills.log"
	AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh --cli >/dev/null
	[[ -x $root/bin/claude && -x $root/home/.local/bin/codex && ! -e $root/skills.log ]]
	[[ ! -e $root/home/.claude && ! -e $root/home/.codex ]]
	if grep -Fq 'claude plugin' "$root/agents.log"; then
		return 1
	fi
	# --setup configures an installed agent without installing anything, and refuses a missing one.
	: >"$root/agents.log"
	AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh --setup claude >/dev/null
	[[ -s $root/skills.log && -s $root/home/.claude/CLAUDE.md && ! -e $root/home/.codex ]]
	grep -Fq 'claude plugin install superpowers@claude-plugins-official --yes' "$root/agents.log"
	if grep -Fq 'sudo' "$root/agents.log"; then
		return 1
	fi
	rm -f "$root/bin/claude"
	if output=$(AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh --setup claude 2>&1); then
		return 1
	fi
	grep -Fq 'Claude Code is not installed (no CLI, VS Code extension or Claude Desktop)' <<<"$output"
	# Without the CLI, the Claude Code inside the VS Code extension or Claude Desktop runs the plugin commands:
	# the newest copy of the two. Both read ~/.claude, so the status names them.
	local copy vscode_copy="$root/home/.vscode/extensions/anthropic.claude-code-2.1.300-linux-x64/resources/native-binary/claude"
	local desktop_copy="$root/home/.config/Claude/claude-code/2.1.353/95c3acaccb36/claude"
	for copy in "$vscode_copy" "$desktop_copy"; do
		mkdir -p "${copy%/*}"
		# shellcheck disable=SC2016
		printf '#!/usr/bin/env bash\nprintf "%%s %%s\\n" "$0" "$*" >>"$AI_LOG"\n' >"$copy"
		chmod +x "$copy"
	done
	: >"$root/agents.log"
	output=$(AI_LOG="$root/agents.log" SKILLS_LOG="$root/skills.log" INSTALLER_LOG="$root/installers.log" \
		PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh --setup claude)
	grep -Fq "No Claude Code CLI; using the copy at $desktop_copy" <<<"$output"
	grep -Fqx "$desktop_copy plugin install superpowers@claude-plugins-official --yes" "$root/agents.log"
	if grep -Fq "$vscode_copy" "$root/agents.log"; then
		return 1
	fi
	output=$(PATH="$path" HOME="$root/home" bash common/install-ai-tools.sh --status claude)
	# The mocks record no plugins, so only the apps it names are checked.
	[[ $output == *' (VS Code, Claude Desktop)' ]]
	pass 'AI tools: selected agent only, skipped when current, agents and setup apart, bundled Claude Code'
}

test_git_setup_modes() {
	local root="$test_dir/git-setup"
	mkdir -p "$root/bin" "$root/home"
	cat >"$root/bin/git" <<'EOF'
#!/usr/bin/env bash
if [[ $* == 'config --global --get '* ]]; then
	exit 1
fi
printf 'git %s\n' "$*" >>"$SETUP_LOG"
EOF
	cat >"$root/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >>"$SETUP_LOG"
exit 0
EOF
	printf '#!/usr/bin/env bash\n' >"$root/bin/explorer.exe"
	chmod +x "$root/bin/git" "$root/bin/gh" "$root/bin/explorer.exe"
	# The prompts read the terminal, not stdin (as when piped): answers go through a pseudo-terminal.
	printf 'Test User\ntest@example.com\n' | SETUP_LOG="$root/identity.log" PATH="$root/bin:$PATH" HOME="$root/home" \
		timeout 20 script -qfec 'bash common/setup-git.sh identity </dev/null' /dev/null >/dev/null
	grep -Fqx 'git config --global user.name Test User' "$root/identity.log"
	grep -Fqx 'git config --global user.email test@example.com' "$root/identity.log"
	SETUP_LOG="$root/github.log" PATH="$root/bin:$PATH" HOME="$root/home" WSL_INTEROP=1 \
		bash common/setup-git.sh github >/dev/null
	grep -Fqx 'gh config set browser explorer.exe' "$root/github.log"
	grep -Fqx 'gh auth setup-git --hostname github.com' "$root/github.log"
	if grep -Fq 'git config --global user.' "$root/github.log"; then
		return 1
	fi
	pass 'Git setup: identity and GitHub auth independent'
}
