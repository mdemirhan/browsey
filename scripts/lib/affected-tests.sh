# The test suites a change can reach, for scripts/ci.sh --affected. A suite is the smallest part of a test bundle a run
# can be told to run, and it is chosen by its test file:
#
# - a test file changed: its own suites, and the test files that name a type it declares;
# - a source file changed: in its own module's test bundle and those of the modules above it, the test files of the same
#   area (the folder under the module's, as Sources/BrowseyAppKit/Sidebar and Tests/BrowseyAppKitTests/Sidebar), those
#   named after the file (Paths.swift: PathsTests.swift, PathsGoldenTests.swift), and those that name a type the file
#   declares or extends;
# - a golden changed: the test files that name it;
# - any other file in a test bundle's folder or a module's (a resource): that bundle whole, or the bundles the module
#   reaches;
# - any other file of the repository (a page of the guide, tools/capture/elements.json, Resources/Info.plist, a script):
#   the test files that name it, its name or its folder, and everything if none does, as what reads it isn't known.
#
# A type that more than a quarter of a bundle's test files name (ExplorerHarness, MainWindowController) chooses nothing
# there: through it, every one of them would run, for a change that most often reaches few of them. What it misses is
# caught by the full run before a branch lands. What every test is built with or loads (the test support,
# Package.swift, tools/silent-alerts, a module not known here) runs everything, and docs nothing.

# The test bundles, lowest module first: a module's code reaches its own bundle and those after it.
affected_bundles_order="BrowseyFoundationTests BrowseyFileSystemTests BrowseyOperationsTests BrowseyAppKitTests"

# reaching_bundles <module>: the bundles whose tests can see that module (BrowseyFoundation, ...).
reaching_bundles() {
    local bundle found=0
    for bundle in $affected_bundles_order; do
        [ "$bundle" = "${1}Tests" ] && found=1
        [ "$found" = 1 ] && echo "$bundle"
    done
}

# declared_types <file> [all [top]]: the types a Swift file declares, one a line; with "all", the protocols and type
# aliases too (what other files can name), else the types that can hold tests. A file that only extends types, with
# tests in it, holds its tests in the types it extends. A private or fileprivate type is left out of "all", as no other
# file can name it; with "top", so is a nested one (indented), which another file names through the type around it: a
# test file's helpers (an Input or an Entry of its own) would otherwise choose every test file that says the word.
declared_types() {
    local kinds='class|struct|enum|actor' found
    [ "${2-}" = all ] && kinds="$kinds|protocol|typealias"
    found="$(awk -v kinds="$kinds" -v all="${2-}" -v top="${3-}" '
        /^[[:space:]]*\/\// { next }
        top == "top" && /^[[:space:]]/ { next }
        {
            line = $0
            while (match(line, "(^|[^A-Za-z0-9_.])(" kinds ")[[:space:]]+[A-Z][A-Za-z0-9_]*")) {
                before = substr(line, 1, RSTART)
                declared = substr(line, RSTART, RLENGTH)
                line = substr(line, RSTART + RLENGTH)
                if (all == "all" && before ~ /(^|[^A-Za-z0-9_])(private|fileprivate)[[:space:]]/) continue
                n = split(declared, words, /[[:space:]]+/)
                print words[n]
            }
        }' "$1" 2>/dev/null | sort -u)"
    if [ -z "$found" ] && [ "${2-}" != all ] && grep -q '@Test' "$1" 2>/dev/null; then
        found="$(grep -oE '(^|[^A-Za-z0-9_.])extension[[:space:]]+[A-Z][A-Za-z0-9_]*' "$1" | awk '{ print $NF }' |
            sort -u)"
    fi
    [ -n "$found" ] && echo "$found"
}

# extended_types <file>: the types a Swift file extends (`extension Gadget`), one a line, a comment's left out; each
# part of a dotted name (`extension BrowseyFileSystem.EntryKind`, `extension Store.Stamp`), as a module's or an outer
# type's name is said by most test files and chooses nothing (naming_files), and the type's own by the ones testing it.
extended_types() {
    awk '
        /^[[:space:]]*\/\// { next }
        {
            line = $0
            while (match(line, "(^|[^A-Za-z0-9_.])extension[[:space:]]+[A-Z][A-Za-z0-9_]*(\\.[A-Z][A-Za-z0-9_]*)*")) {
                found = substr(line, RSTART, RLENGTH)
                line = substr(line, RSTART + RLENGTH)
                n = split(found, words, /[[:space:]]+/)
                parts = split(words[n], names, ".")
                for (i = 1; i <= parts; i++) print names[i]
            }
        }' "$1" 2>/dev/null | sort -u
}

# naming_files <bundle> <types file>: the test files of that bundle that name one of the types, each type left out that
# more than a quarter of the bundle's test files name.
naming_files() {
    local dir="Tests/$1" pattern total
    [ -s "$2" ] || return 0
    pattern="$(paste -sd'|' "$2")"
    total="$(find "$dir" -name '*.swift' | wc -l | tr -d ' ')"
    grep -rowE --include='*.swift' "$pattern" "$dir" 2>/dev/null | sort -u |
        awk -F: -v total="$total" '
            { file[NR] = $1; type[NR] = $2; count[$2]++ }
            END { for (i = 1; i <= NR; i++) if (count[type[i]] * 4 <= total) print file[i] }' | sort -u
}

# affected_suites: the changed files on stdin, repository-relative. Prints a line for each bundle they reach:
# "<bundle> all", or "<bundle> <suite>" for each suite chosen; none for a change the tests can't see.
affected_suites() {
    local work file bundle module rest area base types dir
    work="$(mktemp -d)"
    : >"$work/chosen"
    : >"$work/everything"
    : >"$work/whole"
    # The suites that name a file, its name or its folder; with none, all of them.
    readers() {
        dir="$(dirname "$1")"
        [ "$dir" = . ] && dir="$1"
        if ! grep -rlF --include='*.swift' -e "$1" -e "$(basename "$1")" -e "$dir" Tests/Browsey*Tests \
            >"$work/readers" 2>/dev/null; then
            echo all >"$work/everything"
        fi
        awk -F/ '{ print $2, $0 }' "$work/readers" >>"$work/chosen"
    }
    while IFS= read -r file; do
        case "$file" in
        # What a script reads, though written as Markdown (the review scripts' rules for reporting).
        scripts/*.md) readers "$file" ;;
        docs/* | *.md | Sources/Browsey/*) ;;
        Tests/BrowseyTestSupport/* | Tests/BrowseyTestMainLoop/*) echo all >"$work/everything" ;;
        Tests/Golden/*)
            base="$(basename "$file")"
            base="${base%%.*}"
            if ! grep -rlw --include='*.swift' "$base" Tests/Browsey*Tests >"$work/golden" 2>/dev/null; then
                echo all >"$work/everything"
            fi
            awk -F/ '{ print $2, $0 }' "$work/golden" >>"$work/chosen"
            ;;
        Tests/Browsey*Tests/*.swift)
            bundle="$(echo "$file" | cut -d/ -f2)"
            [ -f "$file" ] && echo "$bundle $file changed" >>"$work/chosen"
            { cat "$file" 2>/dev/null || git show "HEAD:$file" 2>/dev/null; } >"$work/source.swift"
            declared_types "$work/source.swift" all top >"$work/types"
            naming_files "$bundle" "$work/types" | sed "s|^|$bundle |" >>"$work/chosen"
            ;;
        Sources/BrowseyFoundation/*.swift | Sources/BrowseyFileSystem/*.swift | Sources/BrowseyOperations/*.swift | \
            Sources/BrowseyAppKit/*.swift)
            module="$(echo "$file" | cut -d/ -f2)"
            rest="${file#Sources/"$module"/}"
            area=""
            [ "$rest" != "${rest#*/}" ] && area="${rest%%/*}"
            base="$(basename "$file" .swift | tr -cd 'A-Za-z0-9')"
            # A file removed is looked at as it was.
            { cat "$file" 2>/dev/null || git show "HEAD:$file" 2>/dev/null || git show "HEAD~1:$file" 2>/dev/null; } \
                >"$work/source.swift"
            # What it declares, and what it extends: a file of extensions (MainWindowController+Tabs.swift) changes the
            # type it extends, whose tests name it, a type most test files name choosing nothing still (naming_files).
            { declared_types "$work/source.swift" all; extended_types "$work/source.swift"; } | sort -u >"$work/types"
            for bundle in $(reaching_bundles "$module"); do
                dir="Tests/$bundle"
                [ -n "$area" ] && [ -d "$dir/$area" ] && find "$dir/$area" -name '*.swift' | sed "s|^|$bundle |" >>"$work/chosen"
                [ -n "$base" ] && find "$dir" -name "${base}*Tests.swift" | sed "s|^|$bundle |" >>"$work/chosen"
                naming_files "$bundle" "$work/types" | sed "s|^|$bundle |" >>"$work/chosen"
            done
            ;;
        Sources/BrowseyFoundation/* | Sources/BrowseyFileSystem/* | Sources/BrowseyOperations/* | Sources/BrowseyAppKit/*)
            reaching_bundles "$(echo "$file" | cut -d/ -f2)" >>"$work/whole"
            ;;
        Tests/Browsey*Tests/*) echo "$file" | cut -d/ -f2 >>"$work/whole" ;;
        Package.swift | Sources/* | Tests/* | tools/silent-alerts/*) echo all >"$work/everything" ;;
        *) readers "$file" ;;
        esac
    done
    if [ -s "$work/everything" ]; then
        for bundle in $affected_bundles_order; do echo "$bundle all"; done
    else
        sort -u "$work/whole" | sed 's/$/ all/'
        # A file chosen by its area, its name or a type it names counts only if it holds tests: the harness of the
        # windowless suites (their container) is in the same area as the windows' code, and through it all of them would
        # run for every change there. Changed itself, it runs what it holds.
        sort -u "$work/chosen" | while read -r bundle file how; do
            grep -qx "$bundle" "$work/whole" && continue
            [ "$how" = changed ] || grep -q '@Test' "$file" || continue
            declared_types "$file" | sed "s|^|$bundle |"
        done | sort -u
    fi
    rm -rf "$work"
}

# suite_filter <suite...>: the test filter that runs those suites and nothing else, wherever each is nested.
suite_filter() {
    local IFS='|'
    echo "[./]($*)/"
}
