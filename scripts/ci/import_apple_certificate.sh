#!/usr/bin/env bash
# Import a .p12 signing certificate (base64 in $CERT_BASE64, password in
# $CERT_PASSWORD) into a throwaway keychain on a GitHub macOS runner.
# Used by the macOS and iOS jobs in .github/workflows/build.yml.
# The keychain lives in $RUNNER_TEMP and dies with the runner.
set -euo pipefail

: "${CERT_BASE64:?CERT_BASE64 is not set}"
: "${CERT_PASSWORD:?CERT_PASSWORD is not set}"

CERT_PATH="$RUNNER_TEMP/signing-cert.p12"
KEYCHAIN_PATH="$RUNNER_TEMP/app-signing.keychain-db"
KEYCHAIN_PASSWORD="$(uuidgen)"

echo "$CERT_BASE64" | base64 --decode > "$CERT_PATH"

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security import "$CERT_PATH" -P "$CERT_PASSWORD" -A -t cert -f pkcs12 -k "$KEYCHAIN_PATH"
security set-key-partition-list -S apple-tool:,apple: -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH" > /dev/null
security list-keychain -d user -s "$KEYCHAIN_PATH"

rm -f "$CERT_PATH"
echo "Apple signing certificate imported into temporary keychain."
