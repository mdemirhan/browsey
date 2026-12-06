#!/bin/bash
# sign_app <app>: signs an app built here with the keychain's Developer ID Application identity (MACOS_SIGN_IDENTITY
# names another), so every copy built on this Mac, debug or release, and the published one, which
# scripts/make-release-app.sh signs with the same team's identity, match one entry in Privacy & Security: what macOS
# allows one (Full Disk Access, Screen Recording, the protected folders) holds for the others and for the next build.
# Ad hoc when the keychain has no identity or can't be used now (locked, over SSH): such a copy is asked again at every
# build. No timestamp, which would ask Apple's server at every build and fail with no network.
# Sets SIGNED to "with Developer ID" or "ad hoc"; returns 1 only when even an ad hoc signature fails.
sign_app() {
    local app="$1" identity output
    identity="${MACOS_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null |
        sed -n 's/.*"\(Developer ID Application:.*\)"/\1/p' | head -1)}"
    # codesign says "replacing existing signature" each time: its output is shown only when it fails.
    if [ -n "$identity" ]; then
        if output="$(codesign --force --timestamp=none --sign "$identity" "$app" 2>&1)"; then
            SIGNED="with Developer ID"
            return 0
        fi
        echo "$output" >&2
        echo "Signed ad hoc instead: what Privacy & Security allowed this app is asked again." >&2
    fi
    if ! output="$(codesign --force --sign - "$app" 2>&1)"; then
        echo "$output" >&2
        echo "codesign failed on $app" >&2
        return 1
    fi
    SIGNED="ad hoc"
}
