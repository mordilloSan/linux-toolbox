# Tare Repo Split Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move Tare, the installer image, out of linux-toolbox into `tare-OS/tare` in a new GitHub organization, with its history. Tare builds from a pinned toolbox release. Then remove the image from the toolbox in v4.0.0.

**Architecture:** Tare uses the toolbox only as a released `install.sh`, pinned by version and SHA-256 in `versions.env`, and drives it only through the toolbox's documented environment variables. Each repo has its own Makefile, tests, CI and gh-release-flow releases. linux-toolbox stays at `mordilloSan/linux-toolbox`.

**Tech Stack:** Bash, GNU Make, GitHub Actions, `gh` with gh-release-flow, git-filter-repo, and the image tooling that already exists (xorriso, QEMU, OVMF).

**Spec:** There is no separate spec document. These are the decisions agreed in conversation on 2026-12-21:
- A new organization holds Tare and, later, one repo per custom extension.
- The history moves with `git filter-repo`.
- Tare uses the toolbox as a pinned release asset.
- linux-toolbox v3.3.0 ships first as the last release with both parts. The split follows, then the toolbox drops the image in v4.0.0.
- The two repos may drift apart.

## Global Constraints

- The organization's login is `tare-OS`.
- Tare repo: `tare-OS/tare`, public, default branch `main`, release branches `dev/vX.Y.Z`. First release: `v0.1.0`.
- Local checkout: `~/Projects/tare`, next to `~/Projects/linux-toolbox`.
- Image files: `dist/tare-amd64.iso`, `dist/tare-amd64.iso.sha256`, `dist/tare-amd64.sizes.txt`.
- `versions.env` (Tare repo root), exactly these keys:
  `TOOLBOX_REPO=mordilloSan/linux-toolbox`, `TOOLBOX_VERSION=v3.3.0`, `TOOLBOX_SHA256=<from Task 1>`.
- The toolbox interface Tare may use: `LINUX_TOOLBOX_PART=image`, `LINUX_TOOLBOX_ENVIRONMENT`, `LINUX_TOOLBOX_ITEMS`, `LINUX_TOOLBOX_DOWNLOADS`, `LINUX_TOOLBOX_NONINTERACTIVE`. Nothing else from the toolbox.
- Tare's own variables are renamed from `LINUX_TOOLBOX_<X>` to `TARE_<X>`. X is one of `BOOT_PATIENCE CACHE COUNTRY DEBIAN_KEYRING INSTALLER_PIN NETINST OVMF_CODE OVMF_VARS TEST_FILES TEST_FROM TEST_NIC TEST_SAVE`.
- These keep their names, because they are the toolbox's own places on the image and in the new system:
  - on the image: the `/linux-toolbox` folder and `/tmp/linux-toolbox-*`
  - in the new system: `/usr/local/share/linux-toolbox`, `/var/log/linux-toolbox` and `/etc/dconf/db/linux_toolbox.d`
- `installers/` keeps its name and layout in Tare. No restructuring in this plan.
- Validation after shell changes: `shellcheck <files> && shfmt -d <files>`. After workflow changes: `actionlint`.
- Steps marked **[you]** are the user's:
  - pushes, tags and releases (auto mode blocks `git push`, `git tag` and `gh release create` for the agent)
  - creating the organization (web only)
  - `sudo`
  - merges, which happen only when the user says so

  Outward-facing `gh` calls by the agent (repo creation, settings) happen only after the user confirms.
- Commits: Conventional Commits, no Co-Authored-By trailers.

## Review Focus

1. **The pinned asset doesn't match `TOOLBOX_SHA256`** (asset replaced, or a pin typo). The fetch stops with a message and writes no output file. Test: Task 4, `test_fetch_toolbox`.
2. **`TOOLBOX=FILE` names a missing file.** The fetch fails with a message and does not fall back to the pinned release. Test: Task 4, `test_fetch_toolbox`.
3. **A network install from Debian's own netinst** with `url=https://github.com/tare-OS/tare/releases/latest/download/debian-preseed.cfg`. `debian-hooks.sh` fetches `debian-hooks.sh`, `debian-late.sh` and `install.sh` from next to the preseed, so a Tare release must carry all four. Check: Task 9, the asset list.
4. **A developer shell with old `LINUX_TOOLBOX_TEST_*` or new `TARE_*` variables exported.** Tare's tests give the same result. Check: Task 4, step 6.
5. **Someone still using `linux-toolbox/releases/latest/download/debian-preseed.cfg` after v4.0.0.** That URL now returns 404. The toolbox README and the v4.0.0 release notes give the versioned v3.3.0 URL and Tare's URL. Check: Task 10, step 5, and Task 11.

---

## Phase A: the last combined toolbox release

### Task 1: Release linux-toolbox v3.3.0

**Files:** none changed (branch `dev/v3.3.0` as it is now)

**Interfaces:**
- Produces: release `v3.3.0` with asset `install.sh`, and its SHA-256, which becomes `TOOLBOX_SHA256` in Task 4.

- [x] **Step 1 [you]: Open the release PR.** In linux-toolbox, run `make open-pr`.
- [x] **Step 2: Wait for the PR's checks.** Run `gh pr checks --watch`. Expected: "Shell scripts", "Dhruva fixes" and "Codacy" pass.
- [x] **Step 3 [you]: Merge the release.** Run `make merge-release`. The Release workflow builds and publishes.
- [x] **Step 4: Verify the release assets.** Run `gh release view v3.3.0 --repo mordilloSan/linux-toolbox --json assets --jq '.assets[].name'`. Expected: `install.sh` and the three `debian-*` files. The ISO and its `.sha256` should be there too, but Tare needs only `install.sh`: the release publishes without an image if the image fails to build.
- [x] **Step 5: Record the pin.** Run `gh release download v3.3.0 --repo mordilloSan/linux-toolbox -p install.sh -D <scratch>/v3.3.0 && sha256sum <scratch>/v3.3.0/install.sh`. Note the hash for Task 4.

---

## Phase B: organization and repo

### Task 2: Create the organization and the empty Tare repo

**Interfaces:**
- Produces: `tare-OS` and an empty public repo `tare-OS/tare` with linux-toolbox's merge settings and security features. Rulesets wait for Task 8, because they would block the first push.

- [x] **Step 1 [you]: Create the organization.** Create it at https://github.com/account/organizations/new on the Free plan, owned by `mordilloSan`. Its login is `tare-OS`.
- [ ] **Step 2: Create the repo.** Run `gh repo create tare-OS/tare --public --description "Tare: a GNOME desktop distribution built on Debian testing"`.
- [ ] **Step 3: Match linux-toolbox's merge settings.** Run `gh repo edit tare-OS/tare --enable-merge-commit --enable-squash-merge=false --enable-rebase-merge=false --enable-wiki=false --enable-projects=false`.
- [ ] **Step 4: Turn on the security features linux-toolbox has.**
  ```bash
  gh api -X PUT repos/tare-OS/tare/private-vulnerability-reporting
  gh api -X PUT repos/tare-OS/tare/vulnerability-alerts
  gh api -X PUT repos/tare-OS/tare/automated-security-fixes
  printf '%s' '{"security_and_analysis":{"secret_scanning":{"status":"enabled"},"secret_scanning_push_protection":{"status":"enabled"}}}' |
    gh api -X PATCH repos/tare-OS/tare --input -
  ```
- [ ] **Step 5: Verify the settings.** Run `gh api repos/tare-OS/tare --jq '{allow_squash_merge, allow_rebase_merge, s: (.security_and_analysis | with_entries(.value |= .status))}'`. Expected: both merge flags are `false`, and `secret_scanning` and `secret_scanning_push_protection` are `enabled`.

---

## Phase C: the Tare repo (in `~/Projects/tare`)

### Task 3: Split the image's history out of linux-toolbox

**Interfaces:**
- Produces: `~/Projects/tare` on `main`, holding only the paths below with their history and no toolbox tags. It is not pushed yet (Task 8).

- [x] **Step 1 [you]: Install git-filter-repo.** Run `sudo apt install git-filter-repo`.
- [x] **Step 2: Clone and filter.**
  ```bash
  git -C ~/Projects/linux-toolbox fetch origin
  git clone --no-tags --single-branch --branch main https://github.com/mordilloSan/linux-toolbox.git ~/Projects/tare
  cd ~/Projects/tare
  git filter-repo --path installers/ --path tests/iso.sh --path .github/workflows/image.yml \
    --path LICENSE --path SECURITY.md --path .shellcheckrc --path .gitignore
  ```
- [x] **Step 3: Verify the history.**
  - Run `git log --oneline | wc -l`. Expected: it equals `git -C ~/Projects/linux-toolbox log --oneline origin/main -- installers/ tests/iso.sh .github/workflows/image.yml LICENSE SECURITY.md .shellcheckrc .gitignore | wc -l`.
  - Run `git ls-files | cut -d/ -f1 | sort -u`. Expected: exactly `.github`, `.gitignore`, `.shellcheckrc`, `LICENSE`, `SECURITY.md`, `installers` and `tests`.
  - Run `git tag | wc -l`. Expected: `0`.
- [x] **Step 4: Add the remote.** Run `git remote add origin https://github.com/tare-OS/tare.git`. Do not push.

### Task 4: Make Tare build and test without the toolbox's source

**Files:**
- Create: `versions.env`, `installers/fetch-toolbox.sh`, `Makefile`, `test`
- Modify: `installers/install-test.sh:20-22` and `:156-160` (`tree_files`), and `tests/iso.sh` (`test_debian_trial` around lines 1487-1529; new `test_fetch_toolbox`)

**Interfaces:**
- Consumes: the v3.3.0 hash from Task 1.
- Produces:
  - `installers/fetch-toolbox.sh OUT`. It reads `TOOLBOX_REPO`, `TOOLBOX_VERSION` and `TOOLBOX_SHA256` from the environment when they are set, and otherwise from `versions.env` in the repo root.
    - With `TOOLBOX=FILE` set, it copies FILE to OUT and says so.
    - Otherwise it downloads `https://github.com/$TOOLBOX_REPO/releases/download/$TOOLBOX_VERSION/install.sh`, checks its SHA-256 and `bash -n`, and only then writes OUT.
    - Exits 1 on any failure, with a message prefixed `fetch-toolbox: `.
  - The `install-test.sh` variable `TARE_TEST_TOOLBOX=FILE`, required with tree files: the `install.sh` to put in the installer.
  - Make targets: `help check test toolbox setup iso boot-test install-test`.

- [x] **Step 1: Write `versions.env`** with the three keys from Global Constraints and the Task 1 hash.
- [x] **Step 2: Write `test`, Tare's test runner.**
  - Copy linux-toolbox's `test` and drop what is the toolbox's: the `LINUX_TOOLBOX_APT_DIR` export, the `os-release` file with its `LINUX_TOOLBOX_OS_RELEASE` export, `source tests/toolbox.sh`, and the groups.
  - Extend the `unset` line with `"${!TARE_@}" "${!TOOLBOX@}"`, keeping `"${!LINUX_TOOLBOX_@}"`.
  - The test list: `test_fetch_toolbox test_debian_install test_debian_iso test_debian_boot test_debian_trial`. With no arguments it runs all of them; with arguments, the tests named. An unknown name exits 2, as now.
- [x] **Step 3: Write the failing test `test_fetch_toolbox` in `tests/iso.sh`.**
  - Root folder: `$test_dir/fetch-toolbox`.
  - Put a `curl` stand-in on `PATH`. It appends its arguments to `$MOCK_LOG` and copies `$root/asset` to the file after `-o`. The asset contains `echo toolbox`.
  - Assertions, each failure checked with `if …; then return 1; fi` (never a bare `!`, which `set -e` ignores):
  ```bash
  run=(env PATH="$root/bin:$PATH" MOCK_LOG="$root/log" TOOLBOX_REPO=owner/toolbox TOOLBOX_VERSION=v9.9.9)
  sum=$(sha256sum "$root/asset" | cut -d' ' -f1)
  "${run[@]}" TOOLBOX_SHA256="$sum" bash installers/fetch-toolbox.sh "$root/out.sh"
  cmp -s "$root/asset" "$root/out.sh"
  grep -Fq 'https://github.com/owner/toolbox/releases/download/v9.9.9/install.sh' "$root/log"
  if "${run[@]}" TOOLBOX_SHA256=0000 bash installers/fetch-toolbox.sh "$root/bad.sh" 2>"$root/err"; then return 1; fi
  grep -Fqx 'fetch-toolbox: install.sh of v9.9.9 does not match TOOLBOX_SHA256 in versions.env.' "$root/err"
  [[ ! -e $root/bad.sh ]]
  : >"$root/log"
  "${run[@]}" TOOLBOX="$root/asset" bash installers/fetch-toolbox.sh "$root/local.sh"
  cmp -s "$root/asset" "$root/local.sh" && [[ ! -s $root/log ]]
  if "${run[@]}" TOOLBOX="$root/missing" bash installers/fetch-toolbox.sh "$root/none.sh" 2>"$root/err"; then return 1; fi
  grep -Fqx "fetch-toolbox: $root/missing is not a file." "$root/err"
  [[ ! -e $root/none.sh ]]
  pass 'the toolbox from its pinned release, or from TOOLBOX'
  ```
- [x] **Step 4: Run the test and confirm it fails.** Run `bash test test_fetch_toolbox`. Expected: FAILED, because `installers/fetch-toolbox.sh` does not exist.
- [x] **Step 5: Write `installers/fetch-toolbox.sh` and finish the move away from the toolbox's source.**
  - `fetch-toolbox.sh`: `set -euo pipefail`. Use `curl -fsSL --proto '=https' --retry 3 -o`, download to a temporary file and move it into place, so OUT exists only after both checks pass.
  - `install-test.sh`: `tree_files` copies `$TARE_TEST_TOOLBOX` in place of running `bash bundle`. When it is unset or not a file, fail with `TARE_TEST_TOOLBOX names no install.sh: make install-test FILES=tree sets it.` Update the usage comment to match.
  - `tests/iso.sh`, `test_debian_trial`:
    - Write a stand-in `$root/toolbox.sh`.
    - Add `TARE_TEST_TOOLBOX="$root/toolbox.sh"` to the `run=(env …)` array at line 1487, after the patience variable. Change the slices `"${run[@]:0:7}"` and `"${run[@]:7}"` in that test to `:0:8` and `:8`.
    - Replace both `cmp -s <(bash bundle) …` with `cmp -s "$root/toolbox.sh" …`.
  - `Makefile`: start from linux-toolbox's, keeping `help`, the status tag, `check`, `setup` and `CACHE`.
    - `SHELL_FILES := $(wildcard installers/*.sh tests/*.sh) test`
    - `toolbox:` runs `@TOOLBOX=$(TOOLBOX) installers/fetch-toolbox.sh dist/install.sh` and prints `$(ok) dist/install.sh: linux-toolbox $(TOOLBOX_VERSION)`, with `include versions.env` for the version.
    - `iso: check test toolbox`.
    - `install-test` passes `TARE_TEST_TOOLBOX=$(if $(FILES),dist/install.sh)` and depends on `toolbox`.
    - Drop `test-toolbox`, `test-iso`, `bundle`, `dhruva` and `dhruva-fixes`.
    - Until Task 5 the variable names stay `LINUX_TOOLBOX_*` and the ISO keeps its old name.
- [x] **Step 6: Run the checks and tests.** Run `make check && make test`, then `TARE_TEST_FILES=tree LINUX_TOOLBOX_TEST_FILES=tree TOOLBOX=/nonexistent bash test`. Expected: every test passes both times. Also run `grep -rn 'bash bundle' installers tests Makefile test`. Expected: no matches.
- [x] **Step 7: Commit.**
  ```bash
  git add versions.env installers/fetch-toolbox.sh installers/install-test.sh tests/iso.sh Makefile test
  git commit -m "feat: build from a pinned linux-toolbox release"
  ```

### Task 5: Give Tare its own names

**Files:**
- Modify: `installers/*.sh`, `installers/debian-preseed.cfg`, `tests/iso.sh`, `Makefile`, `.github/workflows/image.yml` (its file names only)

**Interfaces:**
- Consumes: Task 4's `Makefile` and `test`.
- Produces:
  - the `TARE_*` variables listed in Global Constraints
  - the image files `tare-amd64.*`
  - the preseed URL `https://github.com/tare-OS/tare/releases/latest/download/debian-preseed.cfg`

- [x] **Step 1: Write the failing test `test_tare_names` in `tests/iso.sh` and add it to the list in `test`.** Build the patterns from pieces, so the test file doesn't match itself:
  ```bash
  old=LINUX_TOOLBOX_
  if grep -rEn --exclude-dir=.git --exclude-dir=dist "${old}(BOOT_PATIENCE|CACHE|COUNTRY|DEBIAN_KEYRING|INSTALLER_PIN|NETINST|OVMF_CODE|OVMF_VARS|TEST_[A-Z]+)" . ; then return 1; fi
  if grep -rEn --exclude-dir=.git --exclude-dir=dist "linux-toolbox-debian-""testing|mordilloSan/linux-toolbox/releases/""latest" . ; then return 1; fi
  grep -Fq "url=https://github.com/tare-OS/tare/releases/latest/download/debian-preseed.cfg" installers/debian-preseed.cfg
  pass 'Tare names: its own variables, image files and preseed address'
  ```
- [x] **Step 2: Run the test and confirm it fails.** Run `bash test test_tare_names`. Expected: FAILED, listing the old names.
- [x] **Step 3: Rename.**
  - The `TARE_*` variables, in scripts, tests and the Makefile.
  - `linux-toolbox-debian-testing-amd64` becomes `tare-amd64`, `image.yml` included.
  - The preseed URL in `debian-preseed.cfg` becomes Tare's.
  - In each script's first comment line, `Linux Toolbox:` becomes `Tare:`.
  - Leave the paths listed in Global Constraints alone.
- [x] **Step 4: Run the checks and tests.** Run `make check && make test`. Expected: every test passes, `test_tare_names` included.
- [x] **Step 5: Commit.** Run `git commit -am "refactor: name the image and its settings after Tare"`.

### Task 6: Tare's CI

**Files:**
- Create: `.github/workflows/check.yml`, `.github/workflows/release.yml`, `.github/workflows/codacy.yml`, `.github/dependabot.yml`, `.github/CODEOWNERS`
- Modify: `.github/workflows/image.yml`

**Interfaces:**
- Consumes: `installers/fetch-toolbox.sh` (Task 4) and the `tare-amd64.*` names (Task 5).
- Produces:
  - the required check contexts `Shell scripts` and `Codacy / Codacy Security Scan`, with the same names as linux-toolbox's, so Task 8 can copy its rulesets as they are
  - a release workflow that publishes `tare-amd64.iso`, `tare-amd64.iso.sha256`, `install.sh`, `debian-preseed.cfg`, `debian-hooks.sh` and `debian-late.sh`

- [x] **Step 1: Copy what needs no change.** Copy `codacy.yml`, `dependabot.yml` and `CODEOWNERS` from linux-toolbox exactly as they are. Codacy's reusable workflow in `mordilloSan/.github` is public, so another owner can call it.
- [x] **Step 2: Write `check.yml`.** Start from linux-toolbox's: job `shell`, named `Shell scripts`, with the same triggers and concurrency. Drop the Dhruva job.
  - To install the check tools, read `TOOLBOX_VERSION` from `versions.env` into a step output.
  - Check out `mordilloSan/linux-toolbox` at that ref with `path: .toolbox` and `persist-credentials: false`.
  - Run `LINUX_TOOLBOX_BIN_DIR="$RUNNER_TEMP" bash .toolbox/common/install-shell-tools.sh`, then `rm -rf .toolbox`. These are the same tools, at the same version, as the image's toolbox.
  - Then `make check`, and `timeout 300 script -qec 'make test' /dev/null < <(sleep 600)`.
- [x] **Step 3: Update `image.yml`.** Replace `bash bundle >dist/install.sh` with `installers/fetch-toolbox.sh dist/install.sh`. Task 5 already renamed its files.
- [x] **Step 4: Write `release.yml`.** Start from linux-toolbox's:
  - Keep "Require passing checks", the checkout and "Validate tag".
  - Replace "Build installer" with `installers/fetch-toolbox.sh dist/install.sh` followed by copying the three `debian-*` files and running their `sh -n` checks.
  - Building the image and starting it lose `continue-on-error`, because a Tare release without a working image has no reason to exist. Raise `timeout-minutes` to 60.
  - The upload of the pictures keeps `if: always()`.
  - Publish the six files listed under Produces.
  - Append `Built with linux-toolbox $TOOLBOX_VERSION.` to the notes. Read it from `versions.env` in a step that writes `GITHUB_ENV`.
- [x] **Step 5: Lint the workflows.** Run `actionlint && make check`. Expected: no findings.
- [x] **Step 6: Commit.** Run `git add .github && git commit -m "ci: check, build and release Tare on its own"`.

### Task 7: Tare's README and security policy

**Files:**
- Create: `README.md`
- Modify: `SECURITY.md`

- [x] **Step 1: Write `README.md`.** It has these sections:
  - **What Tare is:** one paragraph.
  - **Install:** linux-toolbox README lines 113-155, the "Automated Debian install" section. Use the new file names and preseed URL, and change paths `installers/…` to stay relative to this repo.
  - **Development:** the `make setup/iso/boot-test/install-test` paragraphs from linux-toolbox README lines 325-332, with the `TARE_*` names.
    - Add: `make iso TOOLBOX=~/Projects/linux-toolbox/dist/install.sh` (after `make bundle` there) tries an unreleased toolbox.
    - Add: `make install-test FILES=tree TOOLBOX=…` tries one without rebuilding the image.
  - **Releases:** gh-release-flow, as in linux-toolbox README lines 339-361. Leave out the Dhruva sentences. A merged release PR publishes the six files.
  - **Bumping the toolbox:**
    1. Edit `TOOLBOX_VERSION` and `TOOLBOX_SHA256` in `versions.env`.
    2. Check the lists in `installers/build-debian-iso.sh` (`release_tools`, `extensions`, `toolbox_packages`) against that tag's `common/install-shell-tools.sh` and `desktop/install-desktop.sh`, and the `items` line in `installers/debian-late.sh` against that tag's `install.sh` help.
    3. Run `make iso && make install-test`.
  - **License:** MIT.
- [x] **Step 2: Update `SECURITY.md`.** Point the reporting link at `https://github.com/tare-OS/tare/security/advisories/new`, and change the affected-version list to "version and hardware".
- [x] **Step 3: Check the links.** Run `grep -n 'mordilloSan/linux-toolbox' README.md SECURITY.md`. Expected: only links meant to point at the toolbox (the bump section and the credit).
- [x] **Step 4: Commit.** Run `git add README.md SECURITY.md && git commit -m "docs: describe Tare, its build and its releases"`.

### Task 8: Publish the repo and protect it

**Interfaces:**
- Consumes: the repo from Task 2 and the commits from Tasks 3-7.

- [ ] **Step 1 [you]: Push.** Run `git -C ~/Projects/tare push -u origin main`.
- [ ] **Step 2: Wait for the first checks.** Run `gh run watch --repo tare-OS/tare $(gh run list --repo tare-OS/tare --workflow Check --limit 1 --json databaseId --jq '.[0].databaseId')`. Expected: the run passes. Codacy runs too.
- [ ] **Step 3: Turn on CodeQL's default setup.** The main ruleset's code-scanning rule needs it. Run `gh api -X PATCH repos/tare-OS/tare/code-scanning/default-setup -f state=configured -f query_suite=default`.
- [ ] **Step 4: Copy linux-toolbox's two rulesets.** The `null` parameters are dropped, because the API takes no parameters on those rules.
  ```bash
  for id in 21858193 27806381; do
    gh api repos/mordilloSan/linux-toolbox/rulesets/$id \
      --jq '{name, target, enforcement, conditions, bypass_actors, rules: [.rules[] | with_entries(select(.value != null))]}' |
      gh api -X POST repos/tare-OS/tare/rulesets --input -
  done
  ```
- [ ] **Step 5: Verify the protection.** Run `gh api repos/tare-OS/tare/rulesets --jq '.[].name'`. Expected: `main branch` and `release tags`.

### Task 9: Release Tare v0.1.0

- [ ] **Step 1 [you]: Open the release branch.** In `~/Projects/tare`, run `gh release-flow start-dev v0.1.0`.
- [ ] **Step 2 [you]: Try the image before merging.** Run `gh workflow run image.yml --ref dev/v0.1.0`, then check that the boot-test pictures show the menu and the installer.
- [ ] **Step 3 [you]: Release.** Run `make open-pr`, then `make merge-release` once the checks pass.
- [ ] **Step 4: Verify the release.** Run `gh release view v0.1.0 --repo tare-OS/tare --json assets,body --jq '[.assets[].name], .body'`. Expected: the six files from Task 6, and the notes ending in `Built with linux-toolbox v3.3.0.`

---

## Phase D: the toolbox without the image (in `~/Projects/linux-toolbox`)

### Task 10: Remove the image from linux-toolbox

**Files:**
- Delete: `installers/` (17 files), `tests/iso.sh`, `.github/workflows/image.yml`
- Modify:
  - `Makefile`: `SHELL_FILES`, and drop the targets `test-toolbox`, `test-iso`, `setup`, `iso`, `boot-test` and `install-test` along with `SETUP_PACKAGES` and `CACHE`
  - `test`: drop `source tests/iso.sh`, the groups and `iso_tests`; tests named as arguments still run alone
  - `.github/workflows/release.yml`
  - `README.md` (lines 113-155, 325-332, and the test sentence in "Releases")
  - `install.sh`: the help text
  - `common/lib.sh:228-229`: a comment
  - `desktop/install-desktop.sh:1403`: a comment

**Interfaces:**
- Consumes: Tare's URL (`https://github.com/tare-OS/tare`) from Task 8.
- Produces: the toolbox's documented interface for OS installers: `LINUX_TOOLBOX_PART=image`, `LINUX_TOOLBOX_ENVIRONMENT`, `LINUX_TOOLBOX_ITEMS`, `LINUX_TOOLBOX_DOWNLOADS`, `LINUX_TOOLBOX_NONINTERACTIVE`.

- [x] **Step 1 [you]: Open the release branch.** Run `gh release-flow start-dev v4.0.0`.
- [x] **Step 2: Delete and edit.**
  - **`release.yml`:** keep "Require passing checks", the checkout, "Validate tag", the bundle with `bash -n`, and publishing `dist/install.sh` alone. Set `timeout-minutes: 10`.
  - **README:** lines 113-155 become a short `## Tare` section:
    - The installer image now lives at `https://github.com/tare-OS/tare`.
    - v3.3.0 is the toolbox's last release with an image.
    - The preseed for Debian's own netinst is at Tare's `releases/latest/download/debian-preseed.cfg`, or, for the old one, `https://github.com/mordilloSan/linux-toolbox/releases/download/v3.3.0/debian-preseed.cfg`.
  - **Document `LINUX_TOOLBOX_DOWNLOADS`:** in `install.sh`'s help, next to `LINUX_TOOLBOX_PART`, and in README's "Options". Its meaning is in `common/lib.sh:228-233`.
  - **Comments:** reword the comments that name `build-debian-iso.sh` or `debian-late.sh` to "an OS installer's image (Tare)". The code stays as it is.
- [x] **Step 3: Run the checks and tests.** Run `make check && make test`. Expected: all the toolbox's tests pass. If one compares `install.sh`'s help text, update its expected text to the new help.
- [x] **Step 4: Check for leftovers.** Run `grep -rEn --exclude-dir=.git --exclude-dir=dist --exclude-dir=docs 'installers/|tests/iso\.sh|test-iso|boot-test|install-test|linux-toolbox-debian-testing|build-debian-iso' .`. Expected: no matches.
- [x] **Step 5: Check the README's new section.** Run `grep -n "releases/download/v3.3.0/debian-preseed.cfg" README.md && grep -n "github.com/tare-OS/tare" README.md`. Expected: both match.
- [x] **Step 6: Commit.**
  ```bash
  git add -A && git commit -m "feat!: move the installer image to its own repository"
  ```
  The commit body names `tare-OS/tare` and the v3.3.0 preseed URL. The footer says: `BREAKING CHANGE: releases no longer carry the installer image or the Debian preseed files.`

### Task 11: Release linux-toolbox v4.0.0

- [ ] **Step 1 [you]: Release.** Run `make open-pr`, check that the PR body (the release notes) carries the `BREAKING CHANGE` line, then run `make merge-release`.
- [ ] **Step 2: Verify the release.** Run `gh release view v4.0.0 --repo mordilloSan/linux-toolbox --json assets --jq '.assets[].name'`. Expected: `install.sh` alone.

---

## Not in this plan

- **The extension template** (`tare-OS/extension-template`) and Tare's code for installing its own extensions from pinned release zips (more `versions.env` keys). This becomes its own plan once there is a first custom extension.
- **The org's `.github` repo** (profile README, default SECURITY.md for every repo). It comes with the extension plan, when there is more than one repo to share it.
- **Renaming the toolbox's paths inside the image and the new system**, and moving `debian-late.sh`'s own dconf files out of `linux_toolbox.d`.
