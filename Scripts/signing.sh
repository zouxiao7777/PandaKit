# Shared by the app, installer and release packager.
configure_signing() {
    local identity=${PANDAKIT_SIGN_IDENTITY:-}
    signing_options=(--force --sign -)
    [[ -n "$identity" ]] || return 0

    local fingerprint
    fingerprint=$(security find-identity -v -p codesigning | awk -F '"' -v requested="$identity" '
        $2 ~ /^Developer ID Application: / {
            split($1, fields, " ")
            hash = fields[2]
            if ($2 == requested || toupper(requested) == hash) print hash
        }
    ')
    if [[ ! "$fingerprint" =~ ^[[:xdigit:]]{40}$ ]]; then
        echo "Select one valid Developer ID Application identity by full name or SHA-1 fingerprint." >&2
        return 1
    fi
    signing_options=(--force --sign "$fingerprint" --options runtime --timestamp)
}

verify_developer_id() {
    codesign --verify --strict -R='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$1"
}

# notarytool accepts a ZIP for an app, but the ticket belongs on the enclosed app.
notarize_and_staple() {
    local submission=$1 target=$2 result status
    result=$(xcrun notarytool submit "$submission" --wait --keychain-profile "$PANDAKIT_NOTARY_PROFILE" --output-format plist) || {
        printf '%s\n' "$result" >&2
        return 1
    }
    status=$(printf '%s' "$result" | plutil -extract status raw -) || return 1
    if [[ "$status" != Accepted ]]; then
        printf 'Apple notarization did not accept %s.\n%s\n' "$target" "$result" >&2
        return 1
    fi
    xcrun stapler staple "$target" || return 1
    xcrun stapler validate "$target"
}
