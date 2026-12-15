#!/bin/bash
# scripts/release.sh <major|minor|patch|X.Y.Z> [--yes] [--dry-run] [--reuse-checks]   the release's run
# scripts/release.sh notes X.Y.Z                                     its notes, from main on GitHub, onto its release
# scripts/release.sh publish X.Y.Z [--yes]                           its draft published, once its notes are on it
# scripts/release.sh cask X.Y.Z                                      the Homebrew cask brought to a published release
#
# The run, from a clean checkout of the commit that is main on GitHub, checks the commit (scripts/ci.sh --full with the large-file tests, the
# release-only tests and the fuzz tests at more cases from a seed of the day, then the tests of real windows), tags it
# vX.Y.Z (the version comes from the tag, see scripts/version.sh), builds the signed and notarized app, pushes the tag,
# and makes a draft GitHub release with the disk image and the ZIP. Nothing is published by this script: publish the
# draft on GitHub. The frame times of scrolling aren't part of a release: scripts/frame-times.sh measures them on demand.
#
# The notes are docs/releases/X.Y.Z.md, written for people and committed to main: the GitHub release's text and the
# guide's What's New page are both made from that one file (docs/process/code.md, "Each release's notes are a file on
# main"). They aren't needed to start: the run takes minutes, and the notes are written and read over meanwhile. The run
# gives the draft the notes when the commit it checks has them already, and a line saying they are coming otherwise;
# "notes" puts them on the release once they are on main on GitHub, and puts them on again after a correction to the
# file. "publish" publishes the draft only when its text is the file's, word for word. The tag's message is the release's
# name alone: the notes are a file, and a tag pushed to GitHub can't be corrected.
#
# The run needs no branch: a checkout of main's commit made for the release (git worktree add --detach <folder>
# origin/main) leaves main free to take the notes while it runs.
#
# The first release is asked for by exact version: there is no release yet for major, minor or patch to count from.
#
# Publishing brings the Homebrew cask to the release ("cask" does it again after a failure): Casks/browsey.rb in the tap
# mdemirhan/homebrew-tap gets the version and the disk image's SHA-256 as GitHub has it, so brew upgrade finds it.
#
# --dry-run stops after saying what it would release. --yes skips the question before the release starts.
#
# --reuse-checks starts again a run that stopped after its checks passed (in the tests of real windows, say), on the
# same commit: scripts/ci.sh --full isn't run again when build/logs/release-checks.txt, which a run writes once it
# passes, names this commit and today's fuzz seed, and what it left in build/ is as it left it. Otherwise it says why and
# runs the checks. The tests of real windows, the signing, the notarizing and the draft are never skipped, and the
# record of the tests run says the checks were reused, from which run.
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"
# shellcheck source=lib/release-lib.sh
source scripts/lib/release-lib.sh
# shellcheck source=lib/test-lock.sh
source scripts/lib/test-lock.sh
# shellcheck source=lib/test-record.sh
source scripts/lib/test-record.sh

OUT_DIR="build/release"
APP_BUNDLE="${OUT_DIR}/Browsey.app"
# The guide's and the README's Download buttons go to releases/latest/download/Browsey-arm64.dmg, which GitHub
# sends to the newest release's asset of that name: keep the name.
SHARE_FILES=("${OUT_DIR}/Browsey-arm64.dmg" "${OUT_DIR}/Browsey-arm64.zip")
USAGE="Usage: scripts/release.sh <major|minor|patch|X.Y.Z> [--yes] [--dry-run] [--reuse-checks]
       scripts/release.sh notes X.Y.Z
       scripts/release.sh publish X.Y.Z [--yes]
       scripts/release.sh cask X.Y.Z"
# The Homebrew tap whose cask a published release updates (tests give a folder of their own).
HOMEBREW_TAP="${BROWSEY_HOMEBREW_TAP:-https://github.com/mdemirhan/homebrew-tap.git}"
# What a run's checks left when they passed, for --reuse-checks: the commit, the fuzz seed, when, and a fingerprint of
# the test bundles' logs and results (the record of the tests run counts them) and the library the tests of real windows
# run with, both of which scripts/ci.sh writes.
CHECKS_RECORD="build/logs/release-checks.txt"
CHECKS_LEFT=(build/logs/bundles build/silent-alerts.dylib)
# The draft's text until its notes are put on it; "publish" refuses it.
NOTES_TO_COME="The notes for this release are being written."

die() {
    echo "$1" >&2
    exit 1
}

# Runs a step with its output on screen; stops the release when it fails.
run() {
    local title="$1"
    shift
    printf '\n==> %s\n' "${title}"
    "$@" || die "${title} failed."
}

# Stops the release when the checkout changed while it ran (a commit, or an edit made in the meantime), so the tag, the
# build and what was checked are the same code.
assert_unchanged_since() {
    if [[ "$(git rev-parse HEAD)" != "$1" ]]; then
        die "HEAD moved during $2: run the release again."
    fi
    if [[ -n "$(git status --porcelain)" ]]; then
        die "Files changed during $2: commit or set them aside, then run again."
    fi
}

# Brings the tap's cask to the published release $1: its version, and the disk image's SHA-256 as GitHub gives it.
# Says why when it can't; changes nothing when the cask has them already.
update_cask() {
    local version="$1" digest folder
    digest="$(gh release view "v${version}" --json assets \
        --jq '.assets[] | select(.name == "Browsey-arm64.dmg") | .digest')" || return 1
    if [[ ! "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]]; then
        echo "GitHub gives no SHA-256 for the disk image of v${version}." >&2
        return 1
    fi
    folder="$(mktemp -d -t browsey-tap)"
    if ! git clone --quiet --depth 1 "${HOMEBREW_TAP}" "${folder}/tap"; then
        rm -rf "${folder}"
        return 1
    fi
    sed -i '' -e "s/^  version \".*\"$/  version \"${version}\"/" \
        -e "s/^  sha256 \".*\"$/  sha256 \"${digest#sha256:}\"/" "${folder}/tap/Casks/browsey.rb"
    if git -C "${folder}/tap" diff --quiet; then
        echo "The cask has ${version} already."
    elif ! git -C "${folder}/tap" commit --quiet --all --message "Browsey ${version}" ||
        ! git -C "${folder}/tap" push --quiet origin HEAD; then
        rm -rf "${folder}"
        return 1
    fi
    rm -rf "${folder}"
}

ACTION=run
REQUEST=""
YES=0
DRY_RUN=0
REUSE_CHECKS=0
if [[ "${1:-}" == notes || "${1:-}" == publish || "${1:-}" == cask ]]; then
    ACTION="$1"
    shift
fi
while [[ $# -gt 0 ]]; do
    case "$1" in
        --yes) YES=1 ;;
        --dry-run) [[ "${ACTION}" == run ]] || die "${USAGE}"; DRY_RUN=1 ;;
        --reuse-checks) [[ "${ACTION}" == run ]] || die "${USAGE}"; REUSE_CHECKS=1 ;;
        --*) die "${USAGE}" ;;
        *) [[ -z "${REQUEST}" ]] || die "${USAGE}"; REQUEST="$1" ;;
    esac
    shift
done
[[ -n "${REQUEST}" ]] || die "${USAGE}"

# notes and publish: the release's notes as main on GitHub has them, and what its release on GitHub shows.
if [[ "${ACTION}" != run ]]; then
    [[ "${REQUEST}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "${USAGE}"
    TAG="v${REQUEST}"
    NOTES_FILE="docs/releases/${REQUEST}.md"
    command -v gh >/dev/null || die "gh isn't installed: the release is on GitHub."
    gh auth status >/dev/null 2>&1 || die "gh isn't signed in to GitHub: run gh auth login first."
    if [[ "${ACTION}" == cask ]]; then
        STATE="$(gh release view "${TAG}" --json isDraft --jq .isDraft 2>&1)" ||
            die "There is no release ${TAG} on GitHub: scripts/release.sh makes it. (${STATE})"
        [[ "${STATE}" == false ]] || die "${TAG} is a draft: its disk image can't be downloaded until it is published."
        run "Bringing the Homebrew cask to ${REQUEST}" update_cask "${REQUEST}"
        exit 0
    fi
    run "Fetching main from GitHub" git fetch --quiet origin
    NOTES_DIR="$(mktemp -d -t browsey-release)"
    trap 'rm -rf "${NOTES_DIR}"' EXIT
    git show "origin/main:${NOTES_FILE}" >"${NOTES_DIR}/notes.md" 2>/dev/null ||
        die "${NOTES_FILE} isn't on main on GitHub: commit it, land it on main and push main first."
    grep -q '[^[:space:]]' "${NOTES_DIR}/notes.md" || die "${NOTES_FILE} on main is empty."
    STATE="$(gh release view "${TAG}" --json isDraft --jq .isDraft 2>&1)" ||
        die "There is no release ${TAG} on GitHub: scripts/release.sh makes it. (${STATE})"
    if [[ "${ACTION}" == notes ]]; then
        run "Putting ${NOTES_FILE} on the ${TAG} release" gh release edit "${TAG}" --notes-file "${NOTES_DIR}/notes.md"
        if [[ "${STATE}" == true ]]; then
            printf '\nThe draft %s has its notes. Publish it with: scripts/release.sh publish %s\n' "${TAG}" "${REQUEST}"
        else
            printf '\n%s\n' "The release ${TAG} has the corrected notes. Publish the guide again for What's New: scripts/help-site.sh publish"
        fi
        exit 0
    fi
    [[ "${STATE}" == true ]] || die "${TAG} is published already."
    # GitHub may keep the text with Windows line ends, and with or without the last line's end.
    normalized() { tr -d '\r' | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}'; }
    gh release view "${TAG}" --json body --jq .body | normalized >"${NOTES_DIR}/draft.md" ||
        die "gh couldn't read the draft ${TAG}'s text."
    if ! normalized <"${NOTES_DIR}/notes.md" | cmp -s - "${NOTES_DIR}/draft.md"; then
        die "The draft ${TAG}'s text isn't ${NOTES_FILE} as main on GitHub has it: put the notes on first (scripts/release.sh notes ${REQUEST})."
    fi
    if [[ "${YES}" == 0 ]]; then
        ANSWER=""
        read -r -p "Publish ${TAG}? [y/N] " ANSWER || true
        if [[ ! "${ANSWER}" =~ ^[[:space:]]*[yY][[:space:]]*$ ]]; then
            echo "Nothing was done."
            exit 0
        fi
    fi
    run "Publishing ${TAG}" gh release edit "${TAG}" --draft=false
    URL="$(gh release view "${TAG}" --json url --jq .url || true)"
    printf '\n%s\n' "${TAG} is out: ${URL:-see the releases page on GitHub}"
    printf '\n==> %s\n' "Bringing the Homebrew cask to ${REQUEST}"
    if ! update_cask "${REQUEST}"; then
        printf '\n%s\n' "The release is out, but the Homebrew cask is still at the last one: run scripts/release.sh cask ${REQUEST}." \
            "Then publish the guide for What's New: scripts/help-site.sh publish"
        exit 1
    fi
    printf '\n%s\n' "Publish the guide for What's New: scripts/help-site.sh publish"
    exit 0
fi

# What stands in the way of releasing this commit, one a line; nothing when it can be released.
PROBLEMS=""
add_problem() {
    PROBLEMS+="$1"$'\n'
}

if [[ -n "$(git status --porcelain)" ]]; then
    add_problem "There are uncommitted changes: commit or set them aside first."
fi
run "Fetching main and the tags from GitHub" git fetch --quiet --tags origin
if [[ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]]; then
    add_problem "This commit isn't main on GitHub: push main (git push origin main), or check out main's commit (git worktree add --detach <folder> origin/main), so the release is a commit GitHub has."
fi
# Without gh the release would stop only after the tag is on GitHub.
GH_READY=0
if ! command -v gh >/dev/null; then
    add_problem "gh isn't installed: the draft release is made with it."
elif ! gh auth status >/dev/null 2>&1; then
    add_problem "gh isn't signed in to GitHub: run gh auth login first."
else
    GH_READY=1
fi

# The tests that read the fixture trees are skipped without them, which a release mustn't do quietly.
FIXTURES="${BROWSEY_DEV_CACHE:-${HOME}/Library/Caches/browsey-dev}/fixtures"
for tree in names lighthouse large diskimages; do
    if [[ ! -f "${FIXTURES}/${tree}/.fixture-version" ]]; then
        add_problem "The test fixtures aren't built (${FIXTURES}/${tree} is missing): run bun tools/fixtures/generate.ts first."
        break
    fi
done

# The disk image tests are part of what a release checks.
if [[ -n "${BROWSEY_NO_DISK_IMAGES:-}" ]]; then
    add_problem "BROWSEY_NO_DISK_IMAGES is set, which skips the tests on disk images: unset it first."
fi

# What is checked, tagged and built: the commit found clean and on GitHub here.
CHECKED_COMMIT="$(git rev-parse HEAD)"
TAGS="$(git tag --list | release_tags)"
LATEST="$(latest_release <<<"${TAGS}")"

# The release tags on GitHub, whether or not they were fetched here.
REMOTE_TAGS="$(git ls-remote --tags --refs origin | sed 's|.*refs/tags/||' | release_tags)" ||
    die "git couldn't read the tags on GitHub."
LATEST_ON_GITHUB="$(latest_release <<<"${REMOTE_TAGS}")"
LATEST_TAG=""
LATEST_STATE=""
# Without gh, whether the last release is out can't be asked: the problem above says why.
if [[ -n "${LATEST_ON_GITHUB}" && "${GH_READY}" == 1 ]]; then
    LATEST_TAG="v${LATEST_ON_GITHUB}"
    if ANSWER="$(gh release view "${LATEST_TAG}" --json isDraft --jq .isDraft 2>&1)"; then
        if [[ "${ANSWER}" == true ]]; then LATEST_STATE=draft; else LATEST_STATE=published; fi
    elif grep -iq "release not found" <<<"${ANSWER}"; then
        LATEST_STATE=missing
        # The releases made under the app's old name, up to 2.3.1, came with the repository's copy as tags: tags of
        # commits before the rename. Their GitHub releases are in the old repository (docs/decisions.md, "The app is
        # called Browsey"), so they are out.
        if git merge-base --is-ancestor "${LATEST_TAG}" cb6847278a7fd1879dfa405061e9eace0bf70dac 2>/dev/null; then
            LATEST_STATE=published
        fi
    else
        die "gh couldn't tell whether ${LATEST_TAG} is released: ${ANSWER}"
    fi
fi
# A release that didn't finish would be skipped over by the next version: each one is finished, or undone, before another
# is made.
UNFINISHED="$(find_unfinished_releases "${TAGS}" "${REMOTE_TAGS}" "${LATEST_TAG}" "${LATEST_STATE}")"
if [[ -n "${UNFINISHED}" ]]; then
    add_problem "${UNFINISHED}"
fi

if [[ -z "${LATEST}" && "${REQUEST}" =~ ^(major|minor|patch)$ ]]; then
    die "There is no release yet for ${REQUEST} to count from: ask for the first one by exact version, like 0.1.0.
${USAGE}"
fi
VERSION="$(next_version "${LATEST}" "${REQUEST}" 2>&1)" || die "${VERSION}
${USAGE}"
TAG="v${VERSION}"
if [[ -n "$(git tag --list "${TAG}")" ]]; then
    add_problem "${TAG} already exists."
fi
RELEASED_HERE="$(git tag --points-at HEAD | release_tags | paste -s -d , - | sed 's/,/, /g')"
if [[ -n "${RELEASED_HERE}" ]]; then
    add_problem "This commit is already released as ${RELEASED_HERE}."
fi
if [[ -n "${PROBLEMS}" && "${DRY_RUN}" == 0 ]]; then
    die "${PROBLEMS%$'\n'}"
fi

if [[ -n "${LATEST}" ]]; then
    SUBJECTS="$(git log --no-merges --format=%s "v${LATEST}..HEAD")"
    AFTER=" (after ${LATEST})"
else
    SUBJECTS="$(git log --no-merges --format=%s HEAD)"
    AFTER=""
fi
COMMIT_COUNT="$(grep -c . <<<"${SUBJECTS}" || true)"
printf '\nBrowsey %s%s, from %s, %s commits.\n' "${VERSION}" "${AFTER}" "$(git log -1 --format='%h %s')" "${COMMIT_COUNT}"
NOTES_FILE="docs/releases/${VERSION}.md"
if [[ -f "${NOTES_FILE}" ]] && grep -q '[^[:space:]]' "${NOTES_FILE}"; then
    printf 'The notes: %s, in this commit.\n' "${NOTES_FILE}"
else
    NOTES_FILE=""
    printf 'The notes: docs/releases/%s.md, not in this commit; they go on the draft afterwards.\n' "${VERSION}"
fi

# The fuzz tests draw many more cases than a commit's check, from a seed of the day: a failure names the seed that makes
# it again.
FUZZ_SEED="$(date +%Y%m%d)"
# With --reuse-checks, when the checks this commit passed here earlier today: empty when they run.
CHECKS_PASSED=""
if [[ "${REUSE_CHECKS}" == 1 ]]; then
    if WHY="$(reusable_checks "${CHECKS_RECORD}" "${CHECKED_COMMIT}" "${FUZZ_SEED}" "$(checks_fingerprint "${CHECKS_LEFT[@]}")")"; then
        CHECKS_PASSED="${WHY}"
        printf 'The checks: reused, as this commit passed them here at %s (%s).\n' "${CHECKS_PASSED}" "${CHECKS_RECORD}"
    else
        printf 'The checks: run again, as they can'"'"'t be reused: %s\n' "${WHY}"
    fi
fi

if [[ "${DRY_RUN}" == 1 ]]; then
    while IFS= read -r problem; do
        [[ -z "${problem}" ]] || echo "Would stop: ${problem}"
    done <<<"${PROBLEMS}"
    printf '\nDry run: the tags were fetched; nothing was checked, tagged, built or pushed.\n'
    exit 0
fi
if [[ "${YES}" == 0 ]]; then
    ANSWER=""
    read -r -p "Check, tag, build and draft ${TAG}? [y/N] " ANSWER || true
    if [[ ! "${ANSWER}" =~ ^[[:space:]]*[yY][[:space:]]*$ ]]; then
        echo "Nothing was done."
        exit 0
    fi
fi

CHECKS_TITLE="Clean build with zero warnings, every test including the large-file and release-only ones, format lint, and the release app"
if [[ -n "${CHECKS_PASSED}" ]]; then
    printf '\n==> %s\n' "${CHECKS_TITLE}"
    printf 'Reused: this commit passed them here at %s, at the fuzz seed %s.\n' "${CHECKS_PASSED}" "${FUZZ_SEED}"
else
    # Taken away first: checks that fail or are stopped leave no record of an earlier pass behind them.
    rm -f "${CHECKS_RECORD}"
    printf '\nThe fuzz tests start at seed %s (UNDO_FUZZ_SEED, BATCH_RENAME_FUZZ_SEED).\n' "${FUZZ_SEED}"
    run "${CHECKS_TITLE}" \
        env BROWSEY_LARGE_FILE_TESTS=1 BROWSEY_RELEASE_TESTS=1 UNDO_FUZZ_CASES=1000 UNDO_FUZZ_SEED="${FUZZ_SEED}" \
        BATCH_RENAME_FUZZ_CASES=4000 BATCH_RENAME_FUZZ_SEED="${FUZZ_SEED}" scripts/ci.sh --full
    # A run that stops later, on this commit, can start again without them (--reuse-checks).
    assert_unchanged_since "${CHECKED_COMMIT}" "the checks"
    mkdir -p build/logs
    {
        printf 'commit=%s\n' "${CHECKED_COMMIT}"
        printf 'seed=%s\n' "${FUZZ_SEED}"
        printf 'passed=%s\n' "$(date '+%Y-%m-%d %H:%M')"
        printf 'results=%s\n' "$(checks_fingerprint "${CHECKS_LEFT[@]}")"
    } >"${CHECKS_RECORD}"
fi

# The tests that put windows, menus and a disk on screen: the only tests of real windows, so a release runs them.
GUI_LOG="build/logs/release-gui-tests.log"
mkdir -p build/logs
printf '\n==> %s\n' "The tests that drive real windows"
# Behind the lock scripts/ci.sh takes, so no other test run on this Mac goes on beside them. One test at a time: Swift
# Testing runs suites side by side unless told not to, and these share the app's menu and the screen; the
# `.serialized` container orders only the suites inside it, and one of them is in another test bundle. As scripts/ci.sh
# runs its tests: through the toolchain's own swift (/usr/bin/swift drops the DYLD_ variables) with the library that
# keeps alerts silent and says what ended a process that stopped before its summary (tools/silent-alerts, built by the
# check above), and with the test process sampled when the log stops growing (`watch_stalls`).
: >"${GUI_LOG}"
# Their results: swift test, building XCTest's support too, writes Swift Testing's beside the name it is given
# (release-gui-tests-swift-testing.xml), and the name itself where it doesn't; none of an earlier run is read.
rm -f build/logs/release-gui-tests.xml build/logs/release-gui-tests-swift-testing.xml
with_test_lock "the release's tests of real windows" \
    env BROWSEY_GUI_TESTS=1 DYLD_INSERT_LIBRARIES="${PWD}/build/silent-alerts.dylib" \
    BROWSEY_EXIT_LOG="${PWD}/build/logs/release-gui-tests.exit.txt" \
    "$(xcrun --find swift)" test --no-parallel --filter GUITests \
    --xunit-output "${PWD}/build/logs/release-gui-tests.xml" >>"${GUI_LOG}" 2>&1 &
GUI_TESTS=$!
watch_stalls "${GUI_LOG}" "${GUI_TESTS}" release.sh &
GUI_STALLS=$!
tail -n +1 -f "${GUI_LOG}" &
GUI_FOLLOW=$!
GUI_STATUS=0
wait "${GUI_TESTS}" || GUI_STATUS=$?
# tail's last look, and the stall watch ends with the run.
sleep 1
kill "${GUI_FOLLOW}" "${GUI_STALLS}" 2>/dev/null || true
wait "${GUI_FOLLOW}" "${GUI_STALLS}" 2>/dev/null || true
[[ "${GUI_STATUS}" == 0 ]] || die "The tests that drive real windows failed."
ran_some_tests "${GUI_LOG}" || die "The tests that drive real windows ran no test: --filter GUITests matched none."

# The record of what ran: each test bundle's tests (the large-file, disk image and release-only ones among them) and
# the tests of real windows, run and skipped, each skipped one named. Kept with the release's logs and shown, so the
# report can say which of the suites run only for a release ran.
TEST_RECORD="build/logs/release-${VERSION}-tests.txt"
{
    printf 'The tests run for %s, commit %s, %s.\n' "${TAG}" "${CHECKED_COMMIT}" "$(date '+%Y-%m-%d %H:%M')"
    # The suites only a release runs, each on: with none of their tests skipped below, every one of them ran.
    printf 'Run with: large files, release-only tests, disk images (%s), the tests of real windows.\n' \
        "${BROWSEY_NO_DISK_IMAGES:+off: BROWSEY_NO_DISK_IMAGES is set}${BROWSEY_NO_DISK_IMAGES:-on}"
    # The bundles' counts below are from the checks, so whether they ran in this run is said.
    if [[ -n "${CHECKS_PASSED}" ]]; then
        printf 'The checks (scripts/ci.sh --full, fuzz seed %s): reused from the run that passed them at %s, whose results these are.\n' \
            "${FUZZ_SEED}" "${CHECKS_PASSED}"
    else
        printf 'The checks (scripts/ci.sh --full, fuzz seed %s): run in this run.\n' "${FUZZ_SEED}"
    fi
    # Each test process the check ran wrote its log and was to write its results beside it: one that wrote none is
    # named, not left out. Results with no log of their own (a test's own child process) are counted with their
    # bundle's.
    RESULTS=()
    for log in build/logs/bundles/*.log; do
        [[ -f "${log}" ]] || continue
        bundle="$(basename "${log}" .log)"
        RESULTS+=("${bundle%%-*}=${log%.log}.xml")
    done
    for results in build/logs/bundles/*.xml; do
        [[ -f "${results}" && ! -f "${results%.xml}.log" ]] || continue
        bundle="$(basename "${results}" .xml)"
        RESULTS+=("${bundle%%-*}=${results}")
    done
    # None at all is named as missing, as a file of results is.
    [[ "${#RESULTS[@]}" -gt 0 ]] || RESULTS=("Test bundles=build/logs/bundles/*.xml")
    GUI_RESULTS="build/logs/release-gui-tests-swift-testing.xml"
    [[ -f "${GUI_RESULTS}" ]] || GUI_RESULTS="build/logs/release-gui-tests.xml"
    test_record "${RESULTS[@]}" "Tests of real windows=${GUI_RESULTS}"
} >"${TEST_RECORD}"
printf '\n==> The tests run (%s)\n' "${TEST_RECORD}"
cat "${TEST_RECORD}"

# The checks take minutes: what is tagged must still be what was checked.
assert_unchanged_since "${CHECKED_COMMIT}" "the checks"

TAGGED=0
PUSHED=0
DRAFTED=0
NOTES_DIR=""
finish() {
    local status=$?
    [[ -z "${NOTES_DIR}" ]] || rm -rf "${NOTES_DIR}"
    if [[ "${status}" != 0 && "${PUSHED}" == 0 ]]; then
        # Not on GitHub yet: the tag goes, so the release can simply be tried again.
        if [[ "${TAGGED}" == 1 ]]; then
            git tag -d "${TAG}" >/dev/null 2>&1 || true
            printf '\n%s was taken back; nothing reached GitHub.\n' "${TAG}" >&2
        fi
    elif [[ "${status}" != 0 && "${TAGGED}" == 1 ]]; then
        if [[ "${DRAFTED}" == 0 ]]; then
            printf '\n%s is on GitHub. Finish the release there, or delete the tag (git push origin :%s; git tag -d %s) to start over.\n' \
                "${TAG}" "${TAG}" "${TAG}" >&2
        fi
    fi
    exit "${status}"
}
trap finish EXIT
# Ctrl-C and the like go through finish too, or a stopped release would leave its tag.
trap 'exit 130' INT
trap 'exit 143' TERM HUP

# The tag's message is the release's name; the draft's text is the notes this commit has, or a line saying they are
# coming.
NOTES_DIR="$(mktemp -d -t browsey-release)"
if [[ -n "${NOTES_FILE}" ]]; then
    cp "${NOTES_FILE}" "${NOTES_DIR}/notes.md" || die "${NOTES_FILE} couldn't be read."
else
    echo "${NOTES_TO_COME}" >"${NOTES_DIR}/notes.md"
fi
run "Tagging ${TAG}" git tag -a -m "Browsey ${VERSION}" "${TAG}" "${CHECKED_COMMIT}"
TAGGED=1

run "Building, signing and notarizing the app" scripts/make-release-app.sh --notarize
PLIST="${APP_BUNDLE}/Contents/Info.plist"
BUILT="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${PLIST}")"
RECORDED="$(/usr/libexec/PlistBuddy -c "Print :BrowseyVersion" "${PLIST}")"
if [[ "${BUILT}" != "${VERSION}" || "${RECORDED}" != "${VERSION}" ]]; then
    die "The app was built as ${RECORDED} (bundle ${BUILT}), not ${VERSION}."
fi
for file in "${SHARE_FILES[@]}"; do
    [[ -f "${file}" ]] || die "The build left no ${file}."
done

# The app was built from the working tree: it must still be the tagged commit.
assert_unchanged_since "${CHECKED_COMMIT}" "the build"
# Main is on GitHub already: the release's commit is the one checked there.
run "Pushing ${TAG} to GitHub" git push origin "${TAG}"
PUSHED=1

run "Making a draft release on GitHub" gh release create "${TAG}" --draft --verify-tag --title "${TAG}" \
    --notes-file "${NOTES_DIR}/notes.md" "${SHARE_FILES[@]}"
DRAFTED=1

URL="$(gh release view "${TAG}" --json url --jq .url || true)"
printf '\nDraft release %s is ready: %s\n' "${TAG}" "${URL:-see the releases page on GitHub}"
if [[ -n "${CHECKS_PASSED}" ]]; then
    printf 'Its checks were reused from the run of this commit that passed them at %s (fuzz seed %s).\n' \
        "${CHECKS_PASSED}" "${FUZZ_SEED}"
fi
if [[ -n "${NOTES_FILE}" ]]; then
    printf 'It has its notes. Publish it with: scripts/release.sh publish %s\n' "${VERSION}"
else
    printf 'Its notes come next: commit docs/releases/%s.md, land it on main and push main, then run\nscripts/release.sh notes %s and scripts/release.sh publish %s.\n' "${VERSION}" "${VERSION}" "${VERSION}"
fi
