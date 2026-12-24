#!/usr/bin/env bash
# Registers the release keystore's SHA-1 and SHA-256 fingerprints with the
# Firebase Android app so Google Sign-In works on CI-signed APKs.
# Requires: keytool (java), gcloud (logged in with access to the Firebase project), curl.
# Usage: bash scripts/register_firebase_sha.sh [path/to/keystore.jks]
set -euo pipefail

KEYSTORE="${1:-$HOME/.android-keys/podcast-release.jks}"
PROJECT="podcast-94ce0"
APP_ID="1:127046827865:android:989bae456ff1ce49a29648"
API="https://firebase.googleapis.com/v1beta1/projects/${PROJECT}/androidApps/${APP_ID}/sha"

[ -f "$KEYSTORE" ] || { echo "Keystore not found: $KEYSTORE" >&2; exit 1; }

# keytool prompts for the store password itself; it is never echoed or stored.
CERT_INFO="$(keytool -list -v -keystore "$KEYSTORE")"
SHA1="$(printf '%s\n' "$CERT_INFO" | awk -F': ' '/SHA1:/ {print $2; exit}' | tr -d ':' | tr 'A-F' 'a-f')"
SHA256="$(printf '%s\n' "$CERT_INFO" | awk -F': ' '/SHA256:/ {print $2; exit}' | tr -d ':' | tr 'A-F' 'a-f')"
[ -n "$SHA1" ] && [ -n "$SHA256" ] || { echo "Could not read fingerprints." >&2; exit 1; }

echo "SHA-1:   $SHA1"
echo "SHA-256: $SHA256"

TOKEN="$(gcloud auth print-access-token)"
EXISTING="$(curl -sf -H "Authorization: Bearer $TOKEN" -H "x-goog-user-project: $PROJECT" "$API")"

register() { # $1 hash, $2 type
  if printf '%s' "$EXISTING" | grep -q "\"$1\""; then
    echo "$2 already registered."
    return
  fi
  curl -sf -X POST -H "Authorization: Bearer $TOKEN" -H "x-goog-user-project: $PROJECT" \
    -H "Content-Type: application/json" \
    -d "{\"shaHash\":\"$1\",\"certType\":\"$2\"}" "$API" >/dev/null
  echo "$2 registered."
}

register "$SHA1" SHA_1
register "$SHA256" SHA_256
echo "Done. Google Sign-In will now accept APKs signed with this keystore."
