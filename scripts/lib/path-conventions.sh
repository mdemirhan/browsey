# The checks that a path stays as the disk spells it, for scripts/ci.sh: docs/process/paths.md says how a path is
# held, and these find, in the code of Swift sources (not a comment, not what a string literal holds), what goes
# against it.
#
#   path_readbacks         a path read back from a URL                        url-path-readbacks.txt
#   file_url_constructors  URL(fileURLWithPath:), URL(filePath:), a URL      none allowed
#                          respelled by standardizedFileURL or
#                          resolvingSymlinksInPath()
#   path_strings           a declaration named as a path, typed String        path-strings-allowed.txt
#   path_string_keys       a Set<String> or [String: …] named as paths        path-string-keys-allowed.txt
#   path_creators          FileManager making an item by its path             path-creators-allowed.txt
#   path_string_compares   two paths compared by their .string                path-string-compares-allowed.txt
#
# They read text, not types: each finds what can be told from how a line is written, and says below what it can't
# see. They are a net under the compiler, which is the real guard where a path is typed `DiskPath`.
#
# An allow-list holds the lines there may be, one `path/to/File.swift: the line` each, the line without the spaces
# around it; `#` starts a comment, and each group of lines says why they stay. A line is known by its file and its
# text, not its number: one that moves, or has lines added above it, is the same line, and a second one in the file
# is a new one, as is a line written twice that the list holds once. A line that changes is a new line: it is looked
# at again. A line the list holds and the sources no longer have fails the check too, as does one not in that form.
#
# By hand, a check, and the lines it finds today in an allow-list's form:
#   bash -c 'source scripts/lib/path-conventions.sh; path_strings Sources scripts/lib/path-strings-allowed.txt'
#   bash -c 'source scripts/lib/path-conventions.sh; path_allow_lines path_strings_found Sources'

# PATH_CODE_AWK: the awk function code(text), a line of Swift as the checks read it: what a string literal holds is
# taken out ("…" becomes "", a raw `#"…"#` too), except what it interpolates, kept as `\(…)` with the literals inside
# it taken out in turn; and a `//` comment to the line's end is taken out. A multi-line string's fence (`"""`) opens
# and closes nothing: the lines in such a string, and in a block comment (`/* */`), are read as code, and so is a
# regex literal's text.
PATH_CODE_AWK='
function hashes_at(text, at,    count) {
    for (count = 0; substr(text, at + count, 1) == "#"; count++) {}
    return count
}
function skip_literal(text, at, n,    c) {
    for (; at <= n; at++) {
        c = substr(text, at, 1)
        if (c == "\\") at++
        else if (c == "\"") return at
    }
    return n
}
function code(text,    out, i, n, c, quoted, hashes, fence, depth) {
    out = ""; quoted = 0; n = length(text)
    for (i = 1; i <= n; i++) {
        c = substr(text, i, 1)
        if (quoted) {
            fence = substr(text, i + 1, hashes)
            if (c == "\"" && hashes_at(fence, 1) == hashes) { quoted = 0; out = out c; i += hashes }
            else if (c == "\\" && hashes_at(fence, 1) == hashes && substr(text, i + 1 + hashes, 1) == "(") {
                out = out "\\("; depth = 1
                for (i += hashes + 2; i <= n; i++) {
                    c = substr(text, i, 1)
                    if (c == "\"") { i = skip_literal(text, i + 1, n); out = out "\"\""; continue }
                    if (c == "(") depth++
                    else if (c == ")" && --depth == 0) break
                    out = out c
                }
                out = out ")"
            } else if (c == "\\" && hashes == 0) i++
            continue
        }
        hashes = hashes_at(text, i)
        if (substr(text, i + hashes, 3) == "\"\"\"") { out = out substr(text, i, hashes + 3); i += hashes + 2; continue }
        if (substr(text, i + hashes, 1) == "\"") { quoted = 1; out = out "\""; i += hashes; continue }
        if (c == "/" && substr(text, i + 1, 1) == "/") break
        out = out c
    }
    return out
}'

# path_swift_lines <sources> <first pattern> <pattern> [<join end> <join start>]: the lines of the Swift files under
# <sources> whose code (PATH_CODE_AWK) holds <pattern>, as `file:line:text`, by file and line; a line that is all
# comment is never one. Every such line holds <first pattern>, a plainer one: the whole pattern over every line of the
# sources takes seconds. A line whose code ends in <join end> is read as one with the next, if that one's code starts
# with <join start>, under the first one's number: a call wrapped after its `(`. Finding nothing is no failure; grep
# failing is, through the caller's pipefail.
path_swift_lines() {
    local sources="$1" first="$2" pattern="$3" join_end="${4:-}" join_start="${5:-}" lines="" joined="" matched file
    lines="$({ grep -rnE --include='*.swift' "$first" "$sources" || [ $? -eq 1 ]; })" || return
    if [ -n "$join_end" ]; then
        joined="$({ grep -rlE --include='*.swift' "${join_end%\$}"'($|//)' "$sources" || [ $? -eq 1 ]; } |
            while IFS= read -r file; do
                JOIN_END="$join_end" JOIN_START="$join_start" awk "$PATH_CODE_AWK"'
                    held != "" {
                        next_code = code($0)
                        if (next_code ~ ENVIRON["JOIN_START"]) {
                            sub(/^[ \t]+/, "", next_code); print FILENAME ":" number ":" held next_code
                        }
                        held = ""
                    }
                    { line_code = code($0); sub(/[ \t]+$/, "", line_code) }
                    line_code ~ ENVIRON["JOIN_END"] { held = line_code; number = FNR }' "$file"
            done)" || return
        lines="$(printf '%s\n%s' "$joined" "$lines")"
    fi
    matched="$(printf '%s\n' "$lines" | awk "$PATH_CODE_AWK"'
        $0 != "" {
            first = index($0, ":"); rest = substr($0, first + 1); second = index(rest, ":")
            text = code(substr(rest, second + 1))
            if (text !~ /^[ \t]*$/) print substr($0, 1, first + second) text
        }' | { grep -E "$pattern" || [ $? -eq 1 ]; })" || return
    [ -n "$matched" ] || return 0
    # The lines as written, of the places whose code holds the pattern: each place once, a joined line first.
    printf '%s\n' "$lines" | awk '
        function place(line,    first, rest) {
            first = index(line, ":"); rest = substr(line, first + 1)
            return substr(line, 1, first + index(rest, ":") - 1)
        }
        NR == FNR { wanted[place($0)] = 1; next }
        $0 != "" && (place($0) in wanted) && !seen[place($0)]++' <(printf '%s\n' "$matched") - | sort -t: -k1,1 -k2,2n
}

# path_listed <allow-list> <what> <rule> <advice>: fails on each line of its input (`file:line:text`) that the
# allow-list doesn't hold, giving <rule> and <advice> once and then each line's place and <what> before its text; fails
# on each line of the allow-list its input no longer has, and on one not of the form `path/to/File.swift: the line`.
# What to do comes first, as scripts/ci.sh shows only a failed step's first lines.
path_listed() {
    local allowed="$1" what="$2" rule="$3" advice="$4"
    awk -v allowed="$allowed" -v what="$what" -v rule="$rule" -v advice="$advice" '
        function trimmed(text) { gsub(/^[ \t]+|[ \t]+$/, "", text); return text }
        BEGIN {
            while ((getline entry < allowed) > 0) {
                if (entry ~ /^[ \t]*(#|$)/) continue
                at = index(entry, ": ")
                if (at == 0) { malformed[++bad] = entry; continue }
                key = substr(entry, 1, at - 1) SUBSEP trimmed(substr(entry, at + 2))
                if (!(key in listed)) order[++entries] = key
                listed[key]++
            }
        }
        $0 != "" {
            colon = index($0, ":")
            file = substr($0, 1, colon - 1)
            rest = substr($0, colon + 1)
            colon = index(rest, ":")
            text = trimmed(substr(rest, colon + 1))
            if (++found[file SUBSEP text] > listed[file SUBSEP text]) {
                fresh[++fresh_count] = file ":" substr(rest, 1, colon - 1) ": " what ": " text
            }
        }
        END {
            for (i = 1; i <= entries; i++) {
                key = order[i]
                if (found[key] >= listed[key]) continue
                split(key, part, SUBSEP)
                stale[++stale_count] = allowed ": " part[1] " no longer has this line: " part[2]
            }
            if (fresh_count) {
                print rule " (docs/process/paths.md)"
                print advice
                for (i = 1; i <= fresh_count; i++) print fresh[i]
            }
            if (stale_count) {
                print "Take a line that is gone out of " allowed "; one that changed and is still found is listed again as it is now."
                for (i = 1; i <= stale_count; i++) print stale[i]
            }
            if (bad) {
                print "A line of " allowed " is `path/to/File.swift: the line`, a `#` comment or blank; these are neither:"
                for (i = 1; i <= bad; i++) print allowed ": " malformed[i]
            }
            exit fresh_count || stale_count || bad ? 1 : 0
        }'
}

# path_check <check> <sources> <allow-list>: the lines `<check>_found` finds in <sources>, held against the
# allow-list, with the check's `_what`, `_rule` and `_advice`.
path_check() {
    local check="$1" sources="$2" allowed="$3"
    if [ ! -d "$sources" ] || [ ! -f "$allowed" ]; then
        echo "$check: needs the sources folder and the allow-list ($sources, $allowed)"
        return 2
    fi
    "${check}_found" "$sources" |
        path_listed "$allowed" "$("${check}_what")" "$("${check}_rule")" "$("${check}_advice" "$allowed")"
}

# path_allow_lines <check>_found <sources>: what the check finds, in an allow-list's form, for a list made again.
path_allow_lines() {
    "$1" "$2" | awk '
        $0 != "" {
            colon = index($0, ":")
            file = substr($0, 1, colon - 1)
            rest = substr($0, colon + 1)
            text = substr(rest, index(rest, ":") + 1)
            gsub(/^[ \t]+|[ \t]+$/, "", text)
            print file ": " text
        }'
}

# MARK: A path read back from a URL

# `URL(fileURLWithPath:)`, `standardizedFileURL` and `resolvingSymlinksInPath()` give an accent decomposed whatever
# the disk stores, so a path read from such a URL no longer matches the rows of a listing.
#
# What is found:
#   a URL made and read on one line           URL(fileURLWithPath: x).path, URL(filePath: x)….path
#   a URL's own tidying, then its path        ….standardizedFileURL.path, ….resolvingSymlinksInPath().path
#   a path component added or taken, then it  ….appendingPathComponent("a").path, ….deletingLastPathComponent().path
#   the system's folders                      homeDirectoryForCurrentUser.path, temporaryDirectory.path
#   anything named as a URL                   url.path, fileURL?.path, urls.first?.path, urls.map(\.path)
#   the app's own URLs                        AppStatePaths.…(…).path, currentFolder.path, selectedContentFolder?.path,
#                                             userData.path, and `comparablePath`, a URL's path for comparing
#
# Can't see: a `.path` on a URL held under a plain name (`home.path`, `file.path`), which passes as a struct's `.path`
# must.
PATH_READBACKS='URL\((fileURLWithPath|filePath):.*\)[?!]?\.(path|relativePath)\b'
PATH_READBACKS+='|(standardizedFileURL|standardized|absoluteURL|filePathURL|resolvingSymlinksInPath\(\))[?!]?\.(path|relativePath)\b'
PATH_READBACKS+='|(appendingPathComponent|appendingPathExtension|deletingLastPathComponent|deletingPathExtension)\(.*\)\.(path|relativePath)\b'
PATH_READBACKS+='|\b(homeDirectoryForCurrentUser|temporaryDirectory)\.(path|relativePath)\b'
PATH_READBACKS+='|\b[A-Za-z0-9_]*(url|URL|Url)s?\b[?!]?(\.[A-Za-z]+(\(\))?[?!]?)*\.(path|relativePath)\b'
PATH_READBACKS+='|\b[A-Za-z0-9_]*(urls|URLs|Urls)\b.*\\\.(path|relativePath)\b'
PATH_READBACKS+='|\bAppStatePaths\.[A-Za-z]+\(.*\)\.path\b'
PATH_READBACKS+='|\b(currentFolder|selectedFolder|selectedContentFolder|navigationTarget|userData|userDataDirectory)[?!]?\.path\b'
PATH_READBACKS+='|\.comparablePath\b'
# In BrowseyAppKit a `folder` read for its path is taken for a URL, so that a tab or a pane never keeps one of its folder
# again (a pane's folder is its `folderPath`); in the other modules `folder` names structs with a path of their own.
# The lines are searched as grep gives them, `file:line:text`.
PATH_READBACKS+='|^[^:]*/BrowseyAppKit/[^:]*:.*\bfolder[?!]?\.path\b'

path_readbacks_found() { path_swift_lines "$1" '\.(path|relativePath|comparablePath)\b' "$PATH_READBACKS"; }
path_readbacks_what() { echo "a path read back from a URL"; }
path_readbacks_rule() {
    echo "A path is never read back from a URL, which may give an accent decomposed whatever the disk stores: pass on the DiskPath the URL was made from."
}
path_readbacks_advice() {
    echo "Where a URL is all there is (a panel's answer, a folder of the system's), read it with DiskPath(urlSpelling:) and respell it as the disk has it; where it names one of the app's own files, add the line to $1 with its reason."
}

# path_readbacks <sources> <allow-list>
path_readbacks() { path_check path_readbacks "$1" "$2"; }

# MARK: A file URL made from text

# file_url_constructors <sources>: fails on any `URL(fileURLWithPath:)`, `URL(filePath:)`, `URL.init(fileURLWithPath:)`,
# `.init(fileURLWithPath:)`, `NSURL(fileURLWithPath:)` or `NSURL.fileURL(withPath:)`, and on a URL respelled by
# `.standardizedFileURL` or `.resolvingSymlinksInPath()`, which decompose an accent as they do. There is no allow-list:
# the boundary files make a file URL from the path's file-system representation, nothing makes one from text, and a
# link is followed, or ".." taken out, on the `DiskPath` (`asOnDisk()`, `resolved`).
#
# Can't see: a call broken over lines before its label, and a file URL made from text another way
# (`URL(string: "file://…")`).
FILE_URL_CONSTRUCTORS='(^|[^A-Za-z0-9_])((NS)?URL(\.init)?\((fileURLWithPath|filePath):|\.init\((fileURLWithPath|filePath):|NSURL\.fileURL\(withPath:)|\.(standardizedFileURL|resolvingSymlinksInPath\(\))'
file_url_constructors() {
    local sources="$1"
    if [ ! -d "$sources" ]; then
        echo "file_url_constructors: needs the sources folder ($sources)"
        return 2
    fi
    path_swift_lines "$sources" 'fileURLWithPath:|filePath:|fileURL\(withPath:|standardizedFileURL|resolvingSymlinksInPath' "$FILE_URL_CONSTRUCTORS" |
        path_listed /dev/null "a file URL made from text or respelled" \
            "A file URL is made from a DiskPath, never with URL(fileURLWithPath:) or URL(filePath:), nor respelled by .standardizedFileURL or .resolvingSymlinksInPath(): each decomposes an accent whatever the disk stores." \
            "Use path.url(isDirectory:) on the DiskPath when you know whether it is a folder, or path.fileURL() to ask the disk; path.asOnDisk() follows a link, and path.resolved takes out \".\" and \"..\"."
}

# MARK: A path held as a String

# A stored property, a parameter (`inout` too), a tuple's or an enum case's value, or a function's return, whose name
# holds `path` or `Path` (`path`, `folderPath`, `pathsToOpen`), typed `String`, `String?` or `[String]`; and a `var`
# or `let` so named made `[String]()`: Swift's `==` and hashing on `String` take two spellings of a name as one. A
# function's return is read after its parameters, which may hold one level of parentheses (a closure's).
#
# Can't see: a path under another name (`folder`, `root`, `target`, `destination`), a type left to inference
# (`let path = entry.path.string`), a closure's unnamed parameter (`(String) -> Bool`), a variadic one
# (`paths: String...`), a set's or a dictionary's keys (path_string_keys looks at those) and a dictionary's values,
# and a declaration or a function's parameters broken over lines before the type.
PATH_STRING_TYPE='(String|\[String\])[?!]?([^A-Za-z0-9_.?!(]|$)'
PATH_STRINGS='\b([a-z_][A-Za-z0-9_]*)?[pP]ath[A-Za-z0-9_]*:[[:space:]]*(inout[[:space:]]+)?'"$PATH_STRING_TYPE"
PATH_STRINGS+='|\b(var|let)[[:space:]]+([a-z_][A-Za-z0-9_]*)?[pP]ath[A-Za-z0-9_]*[[:space:]]*=[[:space:]]*\[String\]\(\)'
PATH_STRINGS+='|\bfunc ([a-z_][A-Za-z0-9_]*)?[pP]ath[A-Za-z0-9_]*(<[^>]*>)?\(([^()]|\([^()]*\))*\)[[:space:]]*'
PATH_STRINGS+='(async[[:space:]]+)?((re)?throws[[:space:]]+)?->[[:space:]]*'"$PATH_STRING_TYPE"
path_strings_found() { path_swift_lines "$1" '[pP]ath.*String' "$PATH_STRINGS"; }
path_strings_what() { echo "a path held as a String"; }
path_strings_rule() {
    echo "A whole path is a DiskPath, never a String, whose == and hashing take two spellings of a name a disk keeps apart as one."
}
path_strings_advice() {
    echo "Where it is a relative path, text that isn't a path on disk, or a leaf (the string a C call or the system takes), add the line to $1 with its reason."
}

# path_strings <sources> <allow-list>
path_strings() { path_check path_strings "$1" "$2"; }

# MARK: Paths kept by String

# A `Set<String>` or a `[String: …]` on a line whose declaration is named as paths: a stored property, parameter or
# tuple value whose name holds `path` or `Path`, a `var` or `let` so named given one with `=`, or a function so named
# returning one.
#
# Can't see: one named otherwise (`folders`, `seen`, `byKey`), one whose type is left to inference
# (`var seen = Set(paths.map(\.string))`), and the return of a function not named as paths.
PATH_STRING_KEYS='\b([a-z_][A-Za-z0-9_]*)?[pP]ath[A-Za-z0-9_]*:[[:space:]]*(Set<String>|\[String[[:space:]]*:)'
PATH_STRING_KEYS+='|\b(var|let) ([a-z_][A-Za-z0-9_]*)?[pP]ath[A-Za-z0-9_]*[[:space:]]*=[[:space:]]*(Set<String>|\[String[[:space:]]*:)'
PATH_STRING_KEYS+='|\bfunc ([a-z_][A-Za-z0-9_]*)?[pP]ath[A-Za-z0-9_]*\b.*->[[:space:]]*(Set<String>|\[String[[:space:]]*:)'
path_string_keys_found() { path_swift_lines "$1" 'Set<String>|\[String[[:space:]]*:' "$PATH_STRING_KEYS"; }
path_string_keys_what() { echo "paths kept by String"; }
path_string_keys_rule() {
    echo "Paths are kept in a Set<DiskPath> or keyed by DiskPath, never by String, which takes two spellings of a name a disk keeps apart as one key."
}
path_string_keys_advice() {
    echo "Where the keys aren't paths on disk (names, attributes, the system's own keys), add the line to $1 with its reason."
}

# path_string_keys <sources> <allow-list>
path_string_keys() { path_check path_string_keys "$1" "$2"; }

# MARK: FileManager making an item by its path

# `FileManager`'s `createDirectory(atPath:)` and `createFile(atPath:)`, and `write(toFile:)` on `String` or `Data`,
# make a name with a composed accent decomposed. They are for the app's own files only; a person's item is made
# through the write engine or a POSIX call.
#
# A call wrapped after its `(`, a comment after it or not, is read with the line after it when that one starts with
# `atPath:` or `toFile:`.
#
# Can't see: whose item a path names, a call wrapped elsewhere, and FileManager's other calls that take a path
# (`createSymbolicLink(atPath:)`, `copyItem(atPath:)`, `moveItem(atPath:)`), whose spelling of what they make was not
# measured.
PATH_CREATORS='\b(createDirectory|createFile)\([[:space:]]*atPath:|\bwrite\([[:space:]]*toFile:'
path_creators_found() {
    path_swift_lines "$1" 'atPath:|toFile:' "$PATH_CREATORS" \
        '(createDirectory|createFile|write)\([[:space:]]*$' '^[[:space:]]*(atPath|toFile):'
}
path_creators_what() { echo "FileManager makes an item by its path"; }
path_creators_rule() {
    echo "A person's item is made through the write engine or a POSIX call, never with createDirectory(atPath:), createFile(atPath:) or write(toFile:), which make a composed name decomposed."
}
path_creators_advice() {
    echo "Where it makes one of the app's own files (its state, logs, caches), add the line to $1 with its reason."
}

# path_creators <sources> <allow-list>
path_creators() { path_check path_creators "$1" "$2"; }

# MARK: Paths compared by their text

# `.string.hasPrefix(`, and `==` or `!=` with an operand ending in `.string` on either side (not the case `.string`
# alone) and on the other neither a plain text literal (one with nothing interpolated and nothing joined to it by
# `+`), a number, `nil`, `true` nor `false`: two paths compared by their text, which takes two spellings of a name as
# one. `hasPrefix` also cuts by `Character`, so a name that starts with a combining mark is glued to the slash before
# it. An operand is read as a chain of names, `.`, `?`, `!`, literals, calls, subscripts and generic arguments
# (`paths[0].string`, `f(x, y).string`, `Box<T>.of(x).string`), after a `try` or `await`.
#
# It can't tell whose `.string` it is, so a text view's is found too, and is allowed with its reason. Can't see: two
# `String` paths compared with no `.string` (path_strings looks for their declarations), a comparison of what follows
# `.string` (`.string.utf8`, `.string.lowercased()`), an operand in parentheses or after a prefix operator,
# `hasSuffix`, `starts(with:)` and `contains`, and a comparison broken over lines.
PATH_COMPARES_AWK='
function chain(ch) { return ch ~ /[A-Za-z0-9_.?!$"\\]/ }
function left_operand(text, at,    j, end, depth, ch) {
    for (j = at - 1; j > 0 && substr(text, j, 1) ~ /[ \t]/; j--) {}
    end = j
    while (j > 0) {
        ch = substr(text, j, 1)
        if (ch == ")" || ch == "]") {
            for (depth = 0; j > 0; j--) {
                ch = substr(text, j, 1)
                if (ch == ")" || ch == "]") depth++
                else if ((ch == "(" || ch == "[") && --depth == 0) break
            }
            j--
        } else if (chain(ch)) j--
        else break
    }
    left_start = j + 1
    return substr(text, j + 1, end - j)
}
function right_operand(text, at,    k, start, depth, ch, n, word) {
    n = length(text)
    for (k = at + 2; k <= n && substr(text, k, 1) ~ /[ \t]/; k++) {}
    while (match(substr(text, k), /^(try[?!]?|await)[ \t]+/)) k += RLENGTH
    start = k
    while (k <= n) {
        ch = substr(text, k, 1)
        if (ch == "(" || ch == "[") {
            for (depth = 0; k <= n; k++) {
                ch = substr(text, k, 1)
                if (ch == "(" || ch == "[") depth++
                else if ((ch == ")" || ch == "]") && --depth == 0) break
            }
            k++
        } else if (ch == "<" && match(substr(text, k), /^<[A-Za-z0-9_.?, <>]*>[(.]/)) k += RLENGTH - 1
        else if (chain(ch) && !(ch == "!" && substr(text, k + 1, 1) == "=") && !(ch == "?" && substr(text, k + 1, 1) == "?")) k++
        else break
    }
    right_end = k
    return substr(text, start, k - start)
}
function literal(operand) { return operand ~ /^(""|[0-9][0-9_.]*|nil|true|false)$/ }
function stringy(operand) { return operand ~ /[A-Za-z0-9_$)\]?!]\.string[?!]?$/ }
function joined_before(text, at,    j) {
    for (j = at - 1; j > 0 && substr(text, j, 1) ~ /[ \t]/; j--) {}
    return j > 0 && substr(text, j, 1) == "+"
}
function joined_after(text, at,    k) {
    for (k = at; k <= length(text) && substr(text, k, 1) ~ /[ \t]/; k++) {}
    return substr(text, k, 1) == "+"
}
function compares(text,    i, n, two, left, right, left_plain, right_plain) {
    if (text ~ /\.string\.hasPrefix\(/) return 1
    n = length(text)
    for (i = 1; i < n; i++) {
        two = substr(text, i, 2)
        if (two != "==" && two != "!=") continue
        if (substr(text, i + 2, 1) == "=") { i += 2; continue }
        left = left_operand(text, i); right = right_operand(text, i)
        left_plain = literal(left) && !joined_before(text, left_start)
        right_plain = literal(right) && !joined_after(text, right_end)
        if (left != "" && right != "" && (stringy(left) || stringy(right)) && !left_plain && !right_plain) return 1
        i++
    }
    return 0
}'
path_string_compares_found() {
    path_swift_lines "$1" '\.string' '\.string' | awk "$PATH_CODE_AWK$PATH_COMPARES_AWK"'
        { first = index($0, ":"); rest = substr($0, first + 1); if (compares(code(substr(rest, index(rest, ":") + 1)))) print }'
}
path_string_compares_what() { echo "paths compared by their text"; }
path_string_compares_rule() {
    echo "Two paths are compared as DiskPath (==, isInside, isAtOrInside), never by their .string; one compared loosely on purpose goes through a named helper that says why."
}
path_string_compares_advice() {
    echo "Where the text isn't a path on disk, add the line to $1 with its reason."
}

# path_string_compares <sources> <allow-list>
path_string_compares() { path_check path_string_compares "$1" "$2"; }
