# The check that no new fixed sleep is added right before an `#expect` in Tests/, for scripts/ci.sh.
#
# Fixed sleeps make tests slower and hide races that surface under load (docs/state/tech-debt.md, "Tests"). Wait on an
# explicit completion signal, an injectable timer/clock (`TimerScheduling`, `ManualTimers`), or `workCount` +
# `drainMainQueue()` instead.
#
# What is counted: a standalone `Task.sleep(...)`, `Thread.sleep(...)` or `usleep(...)` line in a Swift test file whose
# next non-blank, non-comment line begins with `#expect`.
#
# test_sleeps <tests folder> <allow-list>: fails when a file has more such sleeps than its allow-list cap (or isn't
# listed), and when a file drops below its cap without lowering or removing its allow-list entry.
#
# An allow-list entry is `<path>\t<count>` (an optional third tab-separated note is ignored); `#` starts a comment.
test_sleeps() {
    local tests="$1" allowed="$2"
    if [ ! -d "$tests" ] || [ ! -f "$allowed" ]; then
        echo "test_sleeps: needs the tests folder and the allow-list ($tests, $allowed)"
        return 2
    fi
    local files=()
    while IFS= read -r file; do
        [ -n "$file" ] && files+=("$file")
    done < <(find "$tests" -type f -name '*.swift' | LC_ALL=C sort)
    if [ "${#files[@]}" -eq 0 ]; then
        files=(/dev/null)
    fi
    awk -v allowed="$allowed" '
        BEGIN {
            FS = "\t"
            while ((getline entry < allowed) > 0) {
                if (entry ~ /^[ \t]*(#|$)/) continue
                split(entry, fields, "\t")
                path = fields[1]
                cap = fields[2] + 0
                if (path == "" || cap <= 0) continue
                if (!(path in listed)) order[++entries] = path
                listed[path] = cap
            }
        }
        FNR == 1 { pending = 0; pending_line = 0 }
        {
            if (pending) {
                if ($0 ~ /^[ \t]*$/ || $0 ~ /^[ \t]*\/\//) next
                if ($0 ~ /^[ \t]*#expect([^A-Za-z0-9_]|$)/) {
                    if (!(FILENAME in count)) seen_order[++seen] = FILENAME
                    count[FILENAME]++
                    if (!(FILENAME in first_line)) first_line[FILENAME] = pending_line
                }
                pending = 0
            }
            if ($0 ~ /^[ \t]*((try[?!]?[ \t]+)?(await[ \t]+)?)?(Task\.sleep|Thread\.sleep|usleep)\(/) {
                pending = 1
                pending_line = FNR
            }
        }
        END {
            for (i = 1; i <= seen; i++) {
                path = seen_order[i]
                if (path == "/dev/null") continue
                cap = (path in listed) ? listed[path] : 0
                if (count[path] > cap) {
                    if (cap == 0) {
                        print path ":" first_line[path] ": new fixed sleep before #expect (" count[path] ")"
                    } else {
                        print path ":" first_line[path] ": fixed sleeps before #expect rose from " cap " to " count[path]
                    }
                    fresh++
                }
            }
            for (i = 1; i <= entries; i++) {
                path = order[i]
                found = (path in count) ? count[path] : 0
                if (found < listed[path]) {
                    print allowed ": " path " now has " found " fixed sleeps before #expect (cap " listed[path] ")"
                    stale++
                }
            }
            if (fresh) {
                print "Avoid adding fixed sleeps before #expect in tests (docs/state/tech-debt.md): use an injected timer/clock or an idle-work check with drainMainQueue()."
                print "Where a test genuinely checks wall-clock time or an OS daemon, update " allowed "."
            }
            if (stale) {
                print "Lower or remove entries in " allowed " as fixed sleeps are removed."
            }
            exit fresh || stale ? 1 : 0
        }' "${files[@]}"
}
