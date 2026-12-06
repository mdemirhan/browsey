# The check that the app's old name stays where it belongs, for scripts/ci.sh.
#
# The app was called File Trail until 2.3.1 (docs/decisions.md, "The app is called Browsey"). The old name stays in
# docs/releases (the notes of the releases that went out under it, never changed afterwards) and in the lines that
# scripts/lib/old-name-allowed.txt lists, each a line about the app's history; anywhere else it is a slip.

OLD_NAME='[Ff]ile[ _-]?[Tt]rail|FILE[ _-]?TRAIL'

# old_name_check <allow-list>: fails on each line that has the old name outside docs/releases and the allow-list, and
# on each allow-list entry that no longer matches a line. An entry is a path, a tab, and text the line holds.
old_name_check() {
    local allowed="$1" found status=0
    found="$(git grep -n -I --untracked -E "$OLD_NAME" -- . ':(exclude)docs/releases/' \
        ':(exclude)scripts/lib/old-name.sh' ":(exclude)${allowed}" || true)"
    local path rest text entry_path entry_text ok
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        path="${line%%:*}"
        rest="${line#*:}"
        text="${rest#*:}"
        ok=0
        while IFS=$'\t' read -r entry_path entry_text; do
            [ -n "$entry_path" ] || continue
            if [ "$entry_path" = "$path" ] && [[ "$text" == *"$entry_text"* ]]; then
                ok=1
                break
            fi
        done <"$allowed"
        if [ "$ok" = 0 ]; then
            echo "The old name, outside the history: $line"
            status=1
        fi
    done <<<"$found"
    while IFS=$'\t' read -r entry_path entry_text; do
        [ -n "$entry_path" ] || continue
        if ! grep -F -q -- "$entry_text" "$entry_path" 2>/dev/null; then
            echo "An allowed line of the old name is no longer there: ${entry_path}: ${entry_text}"
            status=1
        fi
    done <"$allowed"
    return "$status"
}
