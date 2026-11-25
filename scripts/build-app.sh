#!/bin/zsh
set -euo pipefail

project_dir="${0:A:h:h}"
cd "$project_dir"

signing_identity="${HORUS_CODE_SIGN_IDENTITY:-}"
if [[ -z "$signing_identity" ]]; then
    identity_output="$(security find-identity -v -p codesigning)"
    typeset -a -U signing_identities=()
    while IFS= read -r identity_line; do
        if [[ "$identity_line" =~ '^[[:space:]]*[[:digit:]]+\)[[:space:]]+([[:xdigit:]]{40})[[:space:]]+"(Apple Development: |Developer ID Application: )[^"]+"[[:space:]]*$' ]]; then
            signing_identities+=("${match[1]}")
        fi
    done <<< "$identity_output"
    case ${#signing_identities} in
        0) signing_identity="-" ;;
        1) signing_identity="${signing_identities[1]}" ;;
        *)
            print -u2 -- "Multiple valid Apple signing identities found. Set HORUS_CODE_SIGN_IDENTITY to the intended identity's name or SHA-1 hash."
            exit 1
            ;;
    esac
fi
if [[ "$signing_identity" == "-" ]]; then
    print -u2 -- "Warning: signing Horus ad hoc. Rebuilding may invalidate Camera, Microphone, and Screen Recording approvals. Set HORUS_CODE_SIGN_IDENTITY to a stable Apple signing identity to preserve them."
fi

swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"
app_dir="$project_dir/build/Horus.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$binary_dir/Horus" "$app_dir/Contents/MacOS/Horus"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
cp "$project_dir/Resources/Brand/horus-logo.png" "$app_dir/Contents/Resources/HorusLogo.png"
swift "$project_dir/scripts/make-icon.swift" "$project_dir/build"
iconutil -c icns "$project_dir/build/AppIcon.iconset" -o "$app_dir/Contents/Resources/AppIcon.icns"
codesign --force --sign "$signing_identity" --identifier app.webcam.studio "$app_dir"
codesign --verify --deep --strict "$app_dir"
print "App built: $app_dir"
