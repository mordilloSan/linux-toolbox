#!/usr/bin/env bash
# Install Codex, Claude Code, and shared skills for the current user.
# Usage: install-ai-tools.sh [--cli | --setup | --status | --sources] [claude] [codex]   (no agent means both)
#   no option  install the agents, then their skills, plugins, guidance and Claude Code settings
#   --cli      install or update only the agents
#   --setup    only the skills, plugins, guidance and settings, for agents that are already installed
#   --status   print in one line whether that setup is current; changes nothing
#   --sources  only add Claude Code's apt repository and its key, where --cli would install from it, without
#              updating apt's lists: install.sh adds every repository first, then updates the lists once
set -euo pipefail

# install.sh puts lib.sh in front of this script; on its own, the script reads the copy beside it.
# shellcheck source=common/lib.sh
declare -F require_user >/dev/null || . "$(dirname -- "${BASH_SOURCE[0]:-/}")/lib.sh" 2>/dev/null ||
	{ echo "lib.sh is missing. Run install.sh, or put lib.sh next to this script." >&2 && exit 1; }
require_user

run_quiet() {
	local output
	if ! output=$("$@" </dev/null 2>&1); then
		[[ -z $output ]] || printf '%s\n' "$output" >&2
		return 1
	fi
}

run_installer() {
	local url=$1 output
	shift
	if ! output=$({ fetch_url "$url" | "$@"; } 2>&1); then
		[[ -z $output ]] || printf '%s\n' "$output" >&2
		return 1
	fi
}

mode=all
case ${1:-} in
--cli | --setup | --status | --sources)
	mode=${1#--}
	shift
	;;
esac
agents=("$@")
((${#agents[@]})) || agents=(claude codex)
for agent in "${agents[@]}"; do
	[[ $agent == claude || $agent == codex ]] || fail "Unknown agent: $agent (expected claude or codex)"
done
selected() { [[ " ${agents[*]} " == *" $1 "* ]]; }

# Include tools installed by the preceding user-level installer step.
export PATH="$HOME/.local/bin:$PATH"
# 'claude plugin' reads the project in the current folder, so start from the home folder instead.
cd "$HOME" 2>/dev/null || cd /
claude_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
codex_dir=${CODEX_HOME:-$HOME/.codex}

# Set claude_cmd to the Claude Code that runs the plugin commands: the CLI, or else the newest bundled copy.
# Its folder holds the version, so it is looked up on every run.
find_claude() {
	claude_cmd=$(command -v claude || true)
	[[ -n $claude_cmd ]] || claude_cmd=$(bundled_claude | sort -t $'\t' -k1,1V | tail -n 1 | cut -f 3)
}

# What the setup installs. --status compares the machine with these, so they are defined before any step runs.
plugins=(gopls-lsp typescript-lsp superpowers frontend-design claude-code-setup)
interface_skills=(
	better-accessibility better-colors better-interface better-layout
	better-typography better-ui better-writing break explain-interface
	interface-review variant
)
# The skill sources (#sha) are pinned; bump one after reading the upstream changes.
go_skills=(
	golang-concurrency golang-context golang-error-handling golang-lint golang-modernize
	golang-security golang-stretchr-testify golang-testing golang-troubleshooting
)
interface_source=jakubkrehel/skills#157da62016338e8693dcff93d47154a9e36f2157
find_skills_source=vercel-labs/skills#d3701c11b1101251af14c9d148f026e1a47ebe17
handoff_source=timyeou1234/context-handoff#00f4ad1af40ecdcd3bad1c7c9a31423b0fa1b272
go_source=samber/cc-skills-golang#bb1d43d98a3f8ab639a0042f90d0ec524e39a477
# Never change the markers: older blocks are found by them and replaced whole on every run.
guidance_begin='<!-- linux-toolbox guidance: managed by install-ai-tools.sh, edits inside are replaced -->'
guidance_end='<!-- end linux-toolbox guidance -->'
guidance_rules=$(
	cat <<-'EOF'
		- For shell-script work, use `shellcheck <files> && shfmt -d <files>` for validation; target relevant files instead of reading every script just to check it.
		- For JSON, especially `gh api` output, use `jq` or `gh --jq` to extract only the fields needed instead of loading raw JSON.
		- For codebase searches, use `rg <pattern>` and `rg --files` to narrow the relevant files instead of reading directories or whole files.
		- For GitHub Actions workflows, run `actionlint` after changes.
		- To read code, locate it with `rg -n` and read only the relevant line range; don't `cat` whole files or several files at once, since everything read stays in context for the rest of the session.
		- When spawning a subagent, name the exact files or line ranges and one deliverable; do quick lookups inline instead of delegating them.
		- Before a multi-agent run, say which model plans, builds and reviews, and give risky code to a stronger model.
		- When asked a question, including "can we X?" or "how can I X?", answer it in detail; read-only investigation is fine, but don't build or change anything until asked to.
		- When the user dislikes or complains about a design choice, lay out the alternatives with their trade-offs and a recommendation, and change nothing until they pick one.
		- Before recommending an option, state each option's rough size: how many files it touches including tests and docs, which layers or components, and any new privileged or public surface. Name the cheap option as cheap, and keep a refactor that a review suggests out of the change unless asked.
		- After changing code (not after reviews or questions), end with a suggested commit message in Conventional Commits format (`type(scope): subject`, scope optional; types like feat, fix, docs, refactor, test, chore): an imperative subject of at most 72 characters, a blank line, then a body explaining what and why, each paragraph on one unwrapped line, with no Co-Authored-By trailers. Never create, amend, or push commits unless asked.
		- Never read, print, or commit secrets such as `.env` files, tokens, or private keys; refer to them by name.
		- In repositories with `dev/vX.Y.Z` release branches, releases go through gh-release-flow (`gh release-flow start-dev vX.Y.Z`, `open-pr`, `merge`); never create tags or GitHub Releases by hand, and merge only when asked.
	EOF
)
guidance_files=()
! selected codex || guidance_files+=("$codex_dir/AGENTS.md")
! selected claude || guidance_files+=("$claude_dir/CLAUDE.md")
settings="$claude_dir/settings.json"
# Where the skills CLI (npx skills) keeps global skills and its record of them. The setup writes the same
# places itself, so a machine set up with either is read alike and the CLI can still list or remove them.
skills_dir="$HOME/.agents/skills"
skill_lock=${XDG_STATE_HOME:+$XDG_STATE_HOME/skills}
skill_lock=${skill_lock:-$HOME/.agents}/.skill-lock.json
lint_hook="$claude_dir/hooks/linux-toolbox-lint.sh"
lint_hook_text=$(
	cat <<'EOF'
#!/usr/bin/env bash
# Installed by linux-toolbox: lints the file Claude Code just edited.
# Findings go to stderr with exit 2, which Claude reads; a missing tool or any other problem exits 0.
file=$(jq -r '.tool_input.file_path // empty' 2>/dev/null) || exit 0
[[ -f $file ]] || exit 0
lint_shell() {
	# SC1071: a .sh file for a shell ShellCheck cannot read, such as zsh.
	! command -v shellcheck >/dev/null || shellcheck -e SC1091,SC1071 -- "$1"
}
case $file in
*/.github/workflows/*.yml | */.github/workflows/*.yaml)
	command -v actionlint >/dev/null || exit 0
	# actionlint exits 1 for findings; other codes are its own errors.
	findings=$(actionlint -no-color "$file" 2>&1) || [[ $? == 1 ]] || exit 0
	;;
*.sh | *.bash) findings=$(lint_shell "$file" 2>&1) ;;
*)
	head -n 1 -- "$file" | grep -Eq '^#!.*\b(ba|da)?sh\b' || exit 0
	findings=$(lint_shell "$file" 2>&1)
	;;
esac
[[ -n $findings ]] || exit 0
printf 'linux-toolbox lint: fix these findings in %s\n%s\n' "$file" "$findings" >&2
exit 2
EOF
)

# Print a guidance file as it should be: the block replaced in place or appended, and loose copies of
# its rules left by older installers dropped. Fails when a start marker has no end marker.
guidance_content() {
	local file=$1
	# Both awk passes drop Windows line endings first, so markers in a CRLF file still match.
	# A start marker not closed by a later end marker would make the rewrite drop the rest of the file.
	GUIDANCE_BEGIN=$guidance_begin GUIDANCE_END=$guidance_end awk '
		{ sub(/\r$/, "") }
		$0 == ENVIRON["GUIDANCE_BEGIN"] { open = 1 }
		$0 == ENVIRON["GUIDANCE_END"] { open = 0 }
		END { exit open }
	' < <(cat -- "$file" 2>/dev/null) || return 1
	GUIDANCE_BEGIN=$guidance_begin GUIDANCE_END=$guidance_end GUIDANCE_RULES=$guidance_rules awk '
		function block() {
			print ENVIRON["GUIDANCE_BEGIN"]
			for (i = 1; i <= n; i++) print rules[i]
			print ENVIRON["GUIDANCE_END"]
			done = 1
		}
		BEGIN {
			n = split(ENVIRON["GUIDANCE_RULES"], rules, "\n")
			for (i = 1; i <= n; i++) managed[rules[i]]
		}
		{ sub(/\r$/, "") }
		$0 == ENVIRON["GUIDANCE_BEGIN"] { skip = 1; if (!done) block(); next }
		skip { if ($0 == ENVIRON["GUIDANCE_END"]) skip = 0; next }
		$0 in managed { next }
		{ print; last = $0; printed = 1 }
		END { if (!done) { if (printed && last != "") print ""; block() } }
	' < <(cat -- "$file" 2>/dev/null)
}

# Print the Claude Code settings as they should be. Fails when the file is not valid JSON.
# Adds missing rules without reordering yours, and replaces older linux-toolbox hooks instead of stacking them.
# attribution.commit "" stops Claude Code adding Co-Authored-By and attribution.pr "" its pull request footer;
# the removal keeps dropping the older guard hook. env.CLAUDE_CODE_TMPDIR, unless already set, keeps Claude Code's
# temporary files on disk rather than in /tmp, which many systems keep in memory; Claude Code creates the folder.
# jq reads the file from a pipe, which a sandboxed Snap jq can do even though it cannot open home files.
settings_content() {
	jq --arg lint "bash $(printf %q "$lint_hook")" --arg tmpdir "$HOME/.cache/claude-tmp" '
		def merge_rules($key; $rules): .permissions[$key] = ((.permissions[$key] // []) as $old | $old + ($rules - $old));
		def without_ours: [(. // [])[] | del(.hooks[]? | select((.command // "") | test("/hooks/linux-toolbox-lint\\.sh|linux-toolbox: commits"))) | select(.hooks != [])];
		merge_rules("deny"; ["Bash(git push:*)", "Bash(git tag:*)", "Bash(gh release create:*)"])
		| merge_rules("ask"; ["Bash(git commit:*)", "Bash(gh pr merge:*)"])
		| if .attribution == false then . else .attribution.commit //= "" | .attribution.pr //= "" end
		| .env.CLAUDE_CODE_TMPDIR //= $tmpdir
		| .hooks.PreToolUse = (.hooks.PreToolUse | without_ours)
		| .hooks.PostToolUse = (.hooks.PostToolUse | without_ours) + [{matcher: "Edit|Write|MultiEdit", hooks: [{type: "command", command: $lint}]}]
	' < <(cat -- "$settings" 2>/dev/null) 2>/dev/null
}

# Succeeds when the skills lock file records every named skill at the commit of its source (repo#sha).
skills_at() {
	local ref=${1#*#}
	shift
	jq -e --arg ref "$ref" '. as $lock | all($ARGS.positional[]; $lock.skills[.].ref == $ref)' --args "$@" \
		< <(cat -- "$skill_lock" 2>/dev/null) >/dev/null 2>&1
}

# Install the named skills from a GitHub repository at a pinned commit (repo#sha), for the selected agents
# unless skill_agents names them. Each skill is the repository's skills/NAME folder. It is copied
# to ~/.agents/skills, which Codex reads, and linked from Claude Code's skills folder; the lock file records its
# commit. This is what "npx skills add --global" does, without Node.js.
install_skills() {
	local repo=${1%%#*} ref=${1#*#} for_agents=${skill_agents:-${agents[*]}} tmp skill link lock
	shift
	tmp=$(mktemp -d)
	if ! fetch_url "https://codeload.github.com/$repo/tar.gz/$ref" -o "$tmp/source.tar.gz" ||
		! mkdir "$tmp/source" || ! tar -xzf "$tmp/source.tar.gz" -C "$tmp/source" --strip-components=1; then
		rm -rf "$tmp"
		fail "Could not download the skills of $repo."
	fi
	for skill; do
		# A link inside a skill could point anywhere on this machine, so such a skill is not installed.
		if [[ ! -f $tmp/source/skills/$skill/SKILL.md || -n $(find "$tmp/source/skills/$skill" -type l -print -quit) ]]; then
			rm -rf "$tmp"
			fail "$repo has no usable skill named $skill at $ref."
		fi
	done
	mkdir -p "$skills_dir" "${skill_lock%/*}"
	for skill; do
		rm -rf "${skills_dir:?}/$skill"
		cp -R "$tmp/source/skills/$skill" "$skills_dir/$skill"
		# The skills CLI leaves this file out too: it describes the skill to a registry, not to an agent.
		rm -f "$skills_dir/$skill/metadata.json"
		[[ " $for_agents " == *' claude '* ]] || continue
		mkdir -p "$claude_dir/skills"
		link=$claude_dir/skills/$skill
		# A skills folder that is itself a link to ~/.agents/skills already holds the copy.
		[[ $link -ef $skills_dir/$skill ]] || { rm -rf "$link" && ln -sr "$skills_dir/$skill" "$link"; }
	done
	rm -rf "$tmp"
	# An unreadable or older-format lock file starts afresh, as the skills CLI does with it.
	lock=$(jq -n --arg repo "$repo" --arg ref "$ref" --arg now "$(date -u +%Y-%m-%dT%H:%M:%S.000Z)" '
		(try input catch null) as $old
		| (if ($old | type) == "object" and ($old.version | type) == "number" and $old.version >= 3
			and ($old.skills | type) == "object" then $old else {version: 3, skills: {}} end)
		| reduce $ARGS.positional[] as $skill (.; .skills[$skill] = {
			source: $repo, sourceType: "github", sourceUrl: "https://github.com/\($repo).git", ref: $ref,
			skillPath: "skills/\($skill)/SKILL.md", skillFolderHash: "",
			installedAt: (.skills[$skill].installedAt // $now), updatedAt: $now})
	' --args "$@" < <(cat -- "$skill_lock" 2>/dev/null)) || fail "Could not record the skills of $repo."
	printf '%s\n' "$lock" >"$skill_lock"
}

# Say in one line which parts of the setup differ from what this script installs. Changes nothing.
# Plugins are not pinned, so they count as current once installed.
print_status() {
	local stale='' file want
	command -v jq >/dev/null || {
		echo unknown
		return
	}
	if ! skills_at "$interface_source" "${interface_skills[@]}" || ! skills_at "$find_skills_source" find-skills ||
		! skills_at "$go_source" "${go_skills[@]}" ||
		{ selected codex && ! skills_at "$handoff_source" context-handoff; }; then
		stale+=', skills'
	fi
	if selected claude && ! jq -e '. as $all | all($ARGS.positional[]; ($all.plugins["\(.)@claude-plugins-official"] // []) | length > 0)' \
		--args "${plugins[@]}" < <(cat -- "$claude_dir/plugins/installed_plugins.json" 2>/dev/null) >/dev/null 2>&1; then
		stale+=', plugins'
	fi
	if [[ ${LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE:-0} != 1 ]]; then
		for file in "${guidance_files[@]}"; do
			# A file with an unclosed marker is left alone by the setup, so it is not reported either.
			if want=$(guidance_content "$file") && [[ $want != "$(cat -- "$file" 2>/dev/null)" ]]; then
				stale+=', guidance'
				break
			fi
		done
		if selected claude; then
			# Settings that are not valid JSON are left alone by the setup too.
			if [[ $(cat -- "$lint_hook" 2>/dev/null) != "$lint_hook_text" ]]; then
				stale+=', guardrails'
			elif want=$(settings_content) &&
				[[ -z $want || $(jq -c . <<<"$want") != "$(jq -c . < <(cat -- "$settings" 2>/dev/null) 2>/dev/null)" ]]; then
				stale+=', guardrails'
			fi
		fi
	fi
	# Name the Claude apps the setup reaches when a bundled copy is among them.
	local apps=() where=''
	if selected claude; then
		mapfile -t apps < <(bundled_claude | cut -f 2 | sort -ru)
		if ((${#apps[@]})); then
			! command -v claude >/dev/null || where='CLI, '
			where=" ($where$(printf '%s, ' "${apps[@]}"))"
			where=${where%, )}')'
		fi
	fi
	if [[ -n $stale ]]; then
		printf 'to update: %s%s\n' "${stale#, }" "$where"
	else
		echo "current$where"
	fi
}

if [[ $mode == status ]]; then
	print_status
	exit 0
fi

# --sources runs before the step that installs jq.
if [[ $mode == sources ]]; then require_commands curl; else require_commands curl jq tar; fi
# pkg_manager is empty on a distribution without apt or dnf: Claude Code then comes from its own installer.
detect_distro
# sudo resets the environment, so pass any proxy settings on explicitly.
mapfile -t root_env < <(proxy_env)
if [[ $mode != setup && $mode != sources ]]; then
	# Claude Code's sandbox needs both bubblewrap and socat on Linux.
	info "Installing or updating bubblewrap and socat..."
	if ! command -v bwrap >/dev/null || ! command -v socat >/dev/null; then
		command -v sudo >/dev/null || fail "sudo is required to install bubblewrap and socat."
		if [[ $pkg_manager == apt ]]; then
			run_quiet sudo env "${root_env[@]}" apt-get -o DPkg::Lock::Timeout=300 install -y -qq bubblewrap socat
		elif [[ $pkg_manager == dnf ]]; then
			run_quiet sudo env "${root_env[@]}" dnf install -y -q bubblewrap socat
		else
			fail "Install bubblewrap and socat with your system package manager."
		fi
	fi
	# Ubuntu 23.10+ blocks unprivileged user namespaces, and bwrap then needs an AppArmor profile.
	if [[ $(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null) == 1 ]] &&
		! bwrap --unshare-user --unshare-net --dev-bind / / true 2>/dev/null; then
		printf ' [NOTICE] AppArmor blocks bubblewrap, so the agent sandbox is off. See https://code.claude.com/docs/en/sandboxing#add-an-apparmor-profile-for-bubblewrap\n' >&2
	fi
	ok "bubblewrap and socat installed"
fi

# Print a command's version number, or nothing when it is missing.
version_of() {
	command -v "$1" >/dev/null || return 0
	"$1" --version 2>/dev/null | grep -Eo '[0-9]+(\.[0-9]+)+' | head -n 1 || true
}

# Install or update an agent unless it already runs the latest version.
# Arguments: name, command, latest version (may be empty), then the install command.
install_agent() {
	local name=$1 command=$2 latest=$3 before after
	shift 3
	before=$(version_of "$command")
	if [[ -n $before && $before == "$latest" ]]; then
		ok "$name $before is already up to date"
		return
	fi
	info "Installing or updating $name${before:+ (found $before)}..."
	"$@"
	hash -r
	command -v "$command" >/dev/null || fail "$name installation failed."
	after=$(version_of "$command")
	if [[ -n $before && $before == "$after" ]]; then
		ok "$name $after is already up to date"
	elif [[ -n $before && -n $after ]]; then
		ok "$name updated from $before to $after"
	else
		ok "$name${after:+ $after} installed"
	fi
}

# The native installer links ~/.local/bin/claude into ~/.local/share/claude, ahead of the package on PATH.
native_claude() {
	[[ $(readlink "$HOME/.local/bin/claude" 2>/dev/null) == "$HOME/.local/share/claude/"* ]]
}

# Add Anthropic's signed apt or dnf repository for Claude Code on the selected channel. A repository the user
# already set up, on either channel, stays. Sets repository_added=1 when it wrote one.
repository_added=0
add_claude_repository() {
	local tmp
	if ! grep -qsE '^[^#]*downloads\.claude\.ai/claude-code/(apt|rpm)/' \
		/etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources /etc/yum.repos.d/*.repo; then
		tmp=$(mktemp -d)
		fetch_url https://downloads.claude.ai/keys/claude-code.asc -o "$tmp/claude-code.asc"
		if ! command -v gpg >/dev/null; then
			if [[ $pkg_manager == apt ]]; then
				run_quiet sudo env "${root_env[@]}" apt-get -o DPkg::Lock::Timeout=300 install -y -qq gpg
			else
				run_quiet sudo env "${root_env[@]}" dnf install -y -q gnupg2
			fi
		fi
		# The fingerprint Anthropic publishes; the key must have no other.
		if [[ $(gpg --show-keys --with-colons "$tmp/claude-code.asc" 2>/dev/null | awk -F: '$1 == "fpr" {print $10}') != 31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE ]]; then
			rm -rf "$tmp"
			echo "The Claude Code signing key does not match its published fingerprint; nothing was installed." >&2
			return 1
		fi
		if [[ $pkg_manager == apt ]]; then
			# In apt's current format (deb822), which apt asks for: it offers to modernize a .list file.
			printf '%s\n' 'Types: deb' "URIs: https://downloads.claude.ai/claude-code/apt/$channel" "Suites: $channel" \
				'Components: main' 'Signed-By: /etc/apt/keyrings/claude-code.asc' >"$tmp/source"
			run_quiet sudo install -D -m 644 "$tmp/claude-code.asc" /etc/apt/keyrings/claude-code.asc
			run_quiet sudo install -D -m 644 "$tmp/source" /etc/apt/sources.list.d/claude-code.sources
		else
			printf '%s\n' '[claude-code]' 'name=Claude Code' "baseurl=https://downloads.claude.ai/claude-code/rpm/$channel" \
				'enabled=1' 'gpgcheck=1' 'gpgkey=https://downloads.claude.ai/keys/claude-code.asc' >"$tmp/source"
			# Import the checked key, so dnf -y does not accept whatever key it downloads.
			run_quiet sudo rpm --import "$tmp/claude-code.asc"
			run_quiet sudo install -D -m 644 "$tmp/source" /etc/yum.repos.d/claude-code.repo
		fi
		rm -rf "$tmp"
		repository_added=1
	fi
}

# Install Claude Code from that repository, so system upgrades update it.
install_claude_package() {
	add_claude_repository
	if [[ $pkg_manager == apt ]]; then
		# install.sh adds every repository first and updates apt's lists once (LINUX_TOOLBOX_APT_FRESH=1).
		if ((repository_added)) || [[ ${LINUX_TOOLBOX_APT_FRESH:-0} != 1 ]]; then
			run_quiet sudo env "${root_env[@]}" apt-get -qq update
		fi
		run_quiet sudo env "${root_env[@]}" apt-get -o DPkg::Lock::Timeout=300 install -y -qq claude-code
	else
		# --best: dnf otherwise skips the upgrade of a package that is already installed.
		run_quiet sudo env "${root_env[@]}" dnf install -y -q --refresh --best claude-code
	fi
	if native_claude; then
		rm -f "$HOME/.local/bin/claude"
		rm -rf "$HOME/.local/share/claude"
		ok "Removed the Claude Code copy from the native installer"
	fi
}

# Users on the stable channel run a release about a week behind 'latest'; install and compare with their channel.
claude_channel() {
	case $(jq -r '.autoUpdatesChannel // empty' "$claude_dir/settings.json" 2>/dev/null) in
	stable | rc) channel=stable ;;
	*) channel=latest ;;
	esac
}

# --sources: the repository alone, where the step below would install the package from it. A Claude Code from
# elsewhere (npm, say) that is up to date stays as it is, so that step decides, and updates the lists itself.
if [[ $mode == sources ]]; then
	if selected claude && [[ $pkg_manager == apt ]] && { native_claude || ! command -v claude >/dev/null; }; then
		claude_channel
		add_claude_repository
	fi
	exit 0
fi

if [[ $mode != setup ]] && selected claude; then
	claude_channel
	latest=$(fetch_url "https://downloads.claude.ai/claude-code-releases/$channel" 2>/dev/null || true)
	if [[ -n $pkg_manager ]]; then
		# A copy from the native installer is replaced by the package even when it is up to date.
		! native_claude || latest=
		install_agent 'Claude Code' claude "$latest" install_claude_package
	else
		install_agent 'Claude Code' claude "$latest" run_installer https://claude.ai/install.sh bash
	fi
fi

if [[ $mode != setup ]] && selected codex; then
	latest=$(fetch_url https://releases.openai.com/codex/channels/latest 2>/dev/null |
		sed -n 's/.*"tag_name": *"rust-v\([^"]*\)".*/\1/p' || true)
	install_agent Codex codex "$latest" run_installer https://chatgpt.com/codex/install.sh env CODEX_NON_INTERACTIVE=1 sh
fi
[[ $mode != cli ]] || exit 0

# The setup: skills, plugins, guidance and Claude Code settings.
! selected codex || command -v codex >/dev/null || fail "codex is not installed. Install it first, or run without --setup."
if selected claude; then
	find_claude
	[[ -n $claude_cmd ]] || fail "Claude Code is not installed (no CLI, VS Code extension or Claude Desktop). Install it first, or run without --setup."
	if ! command -v claude >/dev/null; then
		info "No Claude Code CLI; using the copy at $claude_cmd"
	fi
	info "Installing the Claude Code plugins..."
	# Anthropic's official marketplace; Claude Code normally has it already.
	"$claude_cmd" plugin marketplace update claude-plugins-official >/dev/null 2>&1 ||
		run_quiet "$claude_cmd" plugin marketplace add anthropics/claude-plugins-official
	# The two LSP plugins run gopls and typescript-language-server, which the Go and Node.js steps install.
	for plugin in "${plugins[@]}"; do
		run_quiet "$claude_cmd" plugin install "$plugin@claude-plugins-official" --yes
		ok "$plugin installed"
	done
fi

info "Installing interface skills..."
install_skills "$interface_source" "${interface_skills[@]}"
for skill in "${interface_skills[@]}"; do
	ok "$skill installed"
done

info "Installing find-skills..."
install_skills "$find_skills_source" find-skills
ok "find-skills installed"

if selected codex; then
	info "Installing context-handoff..."
	skill_agents=codex install_skills "$handoff_source" context-handoff
	ok "context-handoff installed"
fi

info "Installing Go skills..."
install_skills "$go_source" "${go_skills[@]}"
for skill in "${go_skills[@]}"; do
	ok "$skill installed"
done

if [[ ${LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE:-0} != 1 ]]; then
	info "Configuring AI agent guidance..."
	for file in "${guidance_files[@]}"; do
		mkdir -p "${file%/*}"
		if ! content=$(guidance_content "$file"); then
			printf ' [NOTICE] %s has a linux-toolbox start marker but no end marker; left unchanged.\n' "$file" >&2
			continue
		fi
		printf '%s\n' "$content" >"$file"
	done
	ok "AI agent guidance configured"
fi

if selected claude && [[ ${LINUX_TOOLBOX_SKIP_AGENT_GUIDANCE:-0} != 1 ]]; then
	info "Configuring Claude Code settings..."
	mkdir -p "${lint_hook%/*}"
	printf '%s\n' "$lint_hook_text" >"$lint_hook"
	[[ -s $settings ]] || printf '{}\n' >"$settings"
	if updated=$(settings_content) && [[ -n $updated ]]; then
		printf '%s\n' "$updated" >"$settings"
		ok "Claude Code settings configured"
	else
		printf ' [NOTICE] %s is not valid JSON; Claude Code settings left unchanged.\n' "$settings" >&2
	fi
fi
