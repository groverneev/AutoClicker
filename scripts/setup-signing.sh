#!/bin/zsh
# Makes sure the local "AutoClicker Local Signing" identity exists and its keychain is unlocked,
# so builds can be signed without a password prompt.
#
# The identity lives in its own keychain. That keychain's random password is kept in your login
# keychain, so neither you nor the build script ever has to type it.
set -euo pipefail

IDENTITY="AutoClicker Local Signing"
KEYCHAIN="$HOME/Library/Keychains/autoclicker-signing.keychain-db"
PASSWORD_SERVICE="AutoClicker signing keychain"

stored_password() {
    security find-generic-password -a "$USER" -s "$PASSWORD_SERVICE" -w 2>/dev/null
}

# Already set up: just unlock it and make sure it stays in the search list.
if [[ -f "$KEYCHAIN" ]] && PASSWORD=$(stored_password) \
    && security unlock-keychain -p "$PASSWORD" "$KEYCHAIN" 2>/dev/null; then
    security set-keychain-settings "$KEYCHAIN" # No auto-lock timeout.
    exit 0
fi

echo "Creating the \"$IDENTITY\" signing identity…"

# A keychain whose password isn't stored can't be unlocked without a prompt, so set it aside.
if [[ -f "$KEYCHAIN" ]]; then
    BACKUP="$KEYCHAIN.old-$(date +%Y%m%d%H%M%S)"
    mv "$KEYCHAIN" "$BACKUP"
    echo "Moved the old signing keychain to $BACKUP"
fi

PASSWORD=$(openssl rand -hex 24)
security add-generic-password -U -a "$USER" -s "$PASSWORD_SERVICE" -w "$PASSWORD" \
    -T /usr/bin/security -j "Unlocks the AutoClicker code signing keychain"

security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -subj "/CN=$IDENTITY" \
    -addext "basicConstraints=critical,CA:false" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" \
    -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
P12_PASSWORD=$(openssl rand -hex 16)
openssl pkcs12 -export -legacy -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -name "$IDENTITY" -passout "pass:$P12_PASSWORD" -out "$WORK/identity.p12"

security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign
# Let codesign use the key without asking.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASSWORD" "$KEYCHAIN" >/dev/null

# Add the keychain to the user search list (keeping the existing ones) so Xcode finds the identity.
EXISTING=("${(@f)$(security list-keychains -d user | sed -e 's/^ *"//' -e 's/"$//')}")
if [[ ${EXISTING[(Ie)$KEYCHAIN]} -eq 0 ]]; then
    security list-keychains -d user -s "${EXISTING[@]}" "$KEYCHAIN"
fi

echo "Created \"$IDENTITY\"."
echo "This is a new signature, so macOS will ask for Accessibility access again:"
echo "remove Auto Clicker from System Settings › Privacy & Security › Accessibility, then re-add it."
