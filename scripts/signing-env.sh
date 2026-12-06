# Sourced by mise tasks. Location of the development signing identity.
#
# The "VHSpaces Dev" certificate lives in its own keychain, outside the user's login keychain
# and keychain search list. macOS ties the Accessibility permission to the certificate, so
# keeping the same certificate keeps the permission across rebuilds.
VHS_SIGN_DIR="${HOME}/.local/share/vhspaces-dev"
VHS_SIGN_KEYCHAIN="${VHS_SIGN_DIR}/signing.keychain-db"
VHS_SIGN_PASSWORD_FILE="${VHS_SIGN_DIR}/keychain-password"
VHS_SIGN_IDENTITY="VHSpaces Dev"

vhs_unlock_keychain() {
    if [[ ! -f "$VHS_SIGN_KEYCHAIN" ]]; then
        echo "error: no signing keychain; run: mise run dev:cert" >&2
        return 1
    fi
    security unlock-keychain -p "$(cat "$VHS_SIGN_PASSWORD_FILE")" "$VHS_SIGN_KEYCHAIN"
}
