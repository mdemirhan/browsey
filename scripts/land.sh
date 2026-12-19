#!/bin/bash
# Usage: scripts/land.sh --one <message-file> [--no-build] [--land]
#        scripts/land.sh --group <message-file> <commit>... [--group <message-file> <commit>...]... [--no-build] [--land]
#
# Squashes the branch checked out here, as it lands on main (docs/process/changes.md, "Landing"): with --one, every
# commit since main becomes one, with the message in the file; with --group, each group becomes one commit with its
# message, in the order the groups are given, and every commit since main must be in exactly one group. The checkpoints
# and review fixes made on the way go into the commit they belong to.
#
# The new commits are made in a scratch worktree, and the branch moves to them only once:
# - the new tip's tree is the old tip's, byte for byte, so the squash lost and changed nothing;
# - each new commit before the last that changes Swift code builds on its own (`swift build --build-tests`), as the
#   squash made trees no one built; --no-build leaves this out (the script's tests).
# Otherwise it stops, and the branch is as it was. It runs no tests: the full run on the branch before the squash
# counts, as the tree is the same.
#
# --land then moves main to the branch by fast-forward, in main's own checkout: the branch must be rebased on main.
#
# Written for macOS's bash 3.2: lists are named outright, with no `mapfile` and no arrays counted from 1 or 0 by guess.
set -euo pipefail

fail() {
    echo "land: $*" >&2
    exit 1
}

builds=1
lands=0
groups=()   # each entry: "<message-file>|<commit> <commit> ..."
current=""

while [ $# -gt 0 ]; do
    case "$1" in
        --one)
            [ $# -ge 2 ] || fail "--one needs a message file"
            [ -z "$current" ] && [ ${#groups[@]} -eq 0 ] || fail "--one is the only group"
            current="$2|ALL"
            shift 2
            ;;
        --group)
            [ $# -ge 2 ] || fail "--group needs a message file"
            [ -n "$current" ] && groups+=("$current")
            current="$2|"
            shift 2
            ;;
        --no-build) builds=0; shift ;;
        --land) lands=1; shift ;;
        -*) fail "unknown option $1" ;;
        *)
            [ -n "$current" ] || fail "a commit before any --group: $1"
            sha="$(git rev-parse --verify --quiet "$1^{commit}")" || fail "not a commit: $1"
            current="$current $sha"
            shift
            ;;
    esac
done
[ -n "$current" ] && groups+=("$current")
[ ${#groups[@]} -gt 0 ] || fail "give --one <message-file>, or --group <message-file> <commit>..."

branch="$(git symbolic-ref --quiet --short HEAD)" || fail "not on a branch"
[ "$branch" != main ] || fail "on main: land a branch of its own"
[ -z "$(git status --porcelain)" ] || fail "the working tree has changes: commit them first"
git merge-base --is-ancestor main HEAD || fail "the branch isn't on main's tip: rebase it on main first"

old="$(git rev-parse HEAD)"
old_tree="$(git rev-parse "HEAD^{tree}")"
commits="$(git rev-list --reverse main..HEAD)"
[ -n "$commits" ] || fail "no commits since main"

# Every commit since main in exactly one group, unless --one takes them all.
if [ "${groups[0]#*|}" != ALL ]; then
    for sha in $commits; do
        count=0
        for group in "${groups[@]}"; do
            for listed in ${group#*|}; do
                [ "$listed" = "$sha" ] && count=$((count + 1))
            done
        done
        [ "$count" -eq 1 ] || fail "commit $(git log --oneline -1 "$sha") is in $count groups, not one"
    done
    for group in "${groups[@]}"; do
        for listed in ${group#*|}; do
            echo "$commits" | grep -qx "$listed" || fail "$(git log --oneline -1 "$listed") isn't a commit since main"
        done
    done
fi
for group in "${groups[@]}"; do
    message="${group%%|*}"
    [ -s "$message" ] || fail "no message in $message"
done

scratch="$(mktemp -d "${TMPDIR:-/tmp}/browsey-land.XXXXXX")"
cleanup() {
    git worktree remove --force "$scratch/tree" >/dev/null 2>&1 || true
    rm -rf "$scratch"
}
trap cleanup EXIT
git worktree add --quiet --detach "$scratch/tree" main

for group in "${groups[@]}"; do
    message="$(cd "$(dirname "${group%%|*}")" && pwd)/$(basename "${group%%|*}")"
    picks="${group#*|}"
    [ "$picks" = ALL ] && picks="$commits"
    # In the branch's order, whatever order the group names them.
    ordered=""
    for sha in $commits; do
        for listed in $picks; do
            [ "$listed" = "$sha" ] && ordered="$ordered $sha"
        done
    done
    # shellcheck disable=SC2086 # the commits are words on purpose
    git -C "$scratch/tree" cherry-pick --no-commit $ordered >/dev/null ||
        fail "the commits of $(basename "$message") don't apply in this order; the branch is as it was"
    git -C "$scratch/tree" add -A
    git -C "$scratch/tree" commit --quiet --file "$message"
done

new="$(git -C "$scratch/tree" rev-parse HEAD)"
[ "$(git rev-parse "$new^{tree}")" = "$old_tree" ] ||
    fail "the squashed tree isn't the branch's (git diff $old $new); the branch is as it was"

if [ "$builds" -eq 1 ]; then
    for sha in $(git rev-list --reverse "main..$new~1"); do
        # grep reads to the end (no -q): stopping at the first match would end git's write with SIGPIPE, which
        # pipefail takes for a failed pipeline, and a long commit's build would be skipped.
        if git diff-tree --no-commit-id --name-only -r "$sha" | grep -E '\.(swift|c|h)$|^Package\.swift$' >/dev/null; then
            git -C "$scratch/tree" checkout --quiet --detach "$sha"
            if ! (cd "$scratch/tree" && swift build --build-tests >"$scratch/build.log" 2>&1); then
                tail -20 "$scratch/build.log" >&2
                fail "$(git log --oneline -1 "$sha") doesn't build on its own; the branch is as it was"
            fi
            echo "land: builds on its own: $(git log --oneline -1 "$sha")"
        fi
    done
fi

git reset --quiet --hard "$new"
echo "land: $branch is $(git rev-list --count "main..$new") commit(s), the same tree as before:"
git log --oneline "main..$new"

if [ "$lands" -eq 1 ]; then
    main_checkout="$(git worktree list --porcelain | awk '/^worktree /{path=substr($0, 10)} /^branch refs\/heads\/main$/{print path}')"
    [ -n "$main_checkout" ] || fail "main isn't checked out anywhere: move it by hand"
    git -C "$main_checkout" merge --quiet --ff-only "$branch" || fail "main didn't move by fast-forward"
    echo "land: main is $(git rev-parse --short main)"
fi
