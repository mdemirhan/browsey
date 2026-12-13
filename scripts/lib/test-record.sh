# The tests a run ran and skipped, from the results its test processes wrote (`--xunit-output`), for a release's
# record of which of the gated suites ran: the tests of real windows, those on disk images, of large files and the
# release-only ones are skipped unless asked for, and a release asks for all of them.
#
# test_record <name=results.xml>...: a line for each name, "<name>: <ran> ran, <skipped> skipped" (several files of one
# name, as a bundle's processes write them, counted together), then each test skipped in every run that had it, by its
# suite (the tests of real windows are skipped by the bundles' run and run by their own); "No test was skipped." where
# none was. A file that isn't there counts nothing and is named, so a run that wrote none shows.
test_record() {
    local entry name file missing="" counts skipped_list
    counts="$(mktemp)"
    skipped_list="$(mktemp)"
    for entry in "$@"; do
        name="${entry%%=*}"
        file="${entry#*=}"
        if [ ! -f "$file" ]; then
            missing="${missing:+$missing, }$file"
            continue
        fi
        awk -v name="$name" -v list="$skipped_list" '
            function close_case() { print (skipping ? "skipped" : "ran") "\t" suite ": " test >> list; open = 0 }
            /<testcase / {
                ran++
                suite = $0; sub(/.*classname="/, "", suite); sub(/".*/, "", suite)
                test = $0; sub(/.* name="/, "", test); sub(/".*/, "", test)
                skipping = 0
                open = 1
                if ($0 ~ /\/>[[:space:]]*$/) { close_case(); next }
            }
            open && !skipping && /<skipped[[:space:]\/>]/ { skipped++; skipping = 1 }
            /<\/testcase>/ { if (open) close_case() }
            END { printf "%s\t%d\t%d\n", name, ran, skipped }' "$file" >>"$counts"
    done
    awk -F'\t' '{ ran[$1] += $2; skipped[$1] += $3; if (!($1 in seen)) { seen[$1] = 1; order[++n] = $1 } }
        END { for (i = 1; i <= n; i++) printf "%s: %d ran, %d skipped\n", order[i], ran[order[i]] - skipped[order[i]], skipped[order[i]] }' "$counts"
    [ -z "$missing" ] || echo "No results in: $missing"
    # A test skipped in one run and run in another ran.
    awk -F'\t' '
        $1 == "skipped" { skipped[$2] = 1 }
        $1 == "ran" { ran[$2] = 1 }
        END { for (test in skipped) if (!(test in ran)) print "  " test }' "$skipped_list" | sort >"$counts"
    if [ -s "$counts" ]; then
        if [ -n "$missing" ]; then echo "Skipped in every run read:"; else echo "Skipped in every run:"; fi
        cat "$counts"
    elif [ -n "$missing" ]; then
        echo "No test was skipped in the results read."
    else
        echo "No test was skipped."
    fi
    rm -f "$counts" "$skipped_list"
}
