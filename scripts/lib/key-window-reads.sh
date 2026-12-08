# The check that the app asks which window has the keyboard in one place, for scripts/ci.sh.
#
# While a menu is open, macOS 27 makes the menu's own window the key window: read straight from `keyWindow`, the menu bar
# took it for another window having the keyboard and dimmed every explorer command in the open menu. The window with
# the keyboard is read through `KeyboardFocus` (Sources/BrowseyAppKit/Menus/MenuWindowFocus.swift), which looks past a
# menu's window. A read of `keyWindow` anywhere else in Sources/ fails the run, unless
# scripts/lib/key-window-reads-allowed.txt lists it, each with the reason no menu can be open as it runs.

# key_window_reads <sources> <allow-list>: fails on each line of <sources> that reads `keyWindow` and isn't allowed, and
# on each allow-list entry that no longer matches a line. An entry is a path, a tab, text the line holds, a tab, and
# the reason.
key_window_reads() {
    local sources="$1" allowed="$2" found status=0
    found="$(git grep -n -I --untracked -w -E 'keyWindow' -- "$sources" || true)"
    local path rest text entry_path entry_text ok
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        path="${line%%:*}"
        rest="${line#*:}"
        text="${rest#*:}"
        ok=0
        while IFS=$'\t' read -r entry_path entry_text _; do
            [ -n "$entry_path" ] || continue
            if [ "$entry_path" = "$path" ] && [[ "$text" == *"$entry_text"* ]]; then
                ok=1
                break
            fi
        done <"$allowed"
        if [ "$ok" = 0 ]; then
            echo "Reads keyWindow, which is an open menu's own window while it is open; use NSApp.windowWithKeyboard" \
                "(KeyboardFocus), or add the line to $allowed with why no menu can be open there: $line"
            status=1
        fi
    done <<<"$found"
    while IFS=$'\t' read -r entry_path entry_text _; do
        [ -n "$entry_path" ] || continue
        if ! grep -F -q -- "$entry_text" "$entry_path" 2>/dev/null; then
            echo "An allowed read of keyWindow is no longer there: ${entry_path}: ${entry_text}"
            status=1
        fi
    done <"$allowed"
    return "$status"
}
