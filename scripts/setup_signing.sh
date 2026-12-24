#!/usr/bin/env bash
# One-time setup of the Android release signing key for CI.
#
#   bash scripts/setup_signing.sh
#
# 1. Creates an RSA-4096 PKCS12 keystore OUTSIDE the repo
#    (default ~/.android-keys/podcast-release.jks). Refuses to overwrite one.
# 2. Uploads it as GitHub Actions secrets KEYSTORE_BASE64, KEYSTORE_PASSWORD,
#    KEY_ALIAS, KEY_PASSWORD. Values go to `gh` via stdin, never as arguments.
#
# If the keystore already exists, the script skips generation and only
# (re)uploads the secrets, after checking that the password opens it.
#
# Requires: keytool (from the openjdk package), gh (logged in), base64.
# Env overrides: KEYSTORE_PATH, KEY_ALIAS, REPO.
set -euo pipefail

REPO="${REPO:-tanakaderoy/Flutter_PodCast}"
KEYSTORE_PATH="${KEYSTORE_PATH:-$HOME/.android-keys/podcast-release.jks}"
KEY_ALIAS="${KEY_ALIAS:-podcast-release}"

die() { echo "Error: $*" >&2; exit 1; }

command -v keytool >/dev/null || die "keytool not found. Install Java 17 (JDK)"
command -v gh >/dev/null || die "gh not found. Install the GitHub CLI: https://cli.github.com"
command -v base64 >/dev/null || die "base64 not found. Install GNU coreutils"
gh auth status >/dev/null 2>&1 || die "gh is not logged in. Run: gh auth login"

# Keep the key out of the git working tree.
case "$(realpath -m "$KEYSTORE_PATH")" in
  "$(git rev-parse --show-toplevel 2>/dev/null || echo /nonexistent)"/*)
    die "KEYSTORE_PATH is inside the repository. Choose a path outside it." ;;
esac

read_secret() { # $1 = prompt, result in REPLY_SECRET
  local a b
  while :; do
    read -r -s -p "$1: " a; echo
    [ "${#a}" -ge 8 ] || { echo "  Use at least 8 characters."; continue; }
    read -r -s -p "  Repeat: " b; echo
    [ "$a" = "$b" ] && break
    echo "  Did not match; try again."
  done
  REPLY_SECRET="$a"
}

if [ -e "$KEYSTORE_PATH" ]; then
  echo "Keystore already exists: $KEYSTORE_PATH"
  echo "Not regenerating it. Its secrets will be (re)uploaded to $REPO."
  read -r -s -p "Keystore password: " STORE_PASS; echo
  export STORE_PASS
  keytool -list -keystore "$KEYSTORE_PATH" -storepass:env STORE_PASS -alias "$KEY_ALIAS" >/dev/null \
    || die "Wrong password, or alias '$KEY_ALIAS' not in keystore (set KEY_ALIAS=...)."
else
  echo "Creating keystore at $KEYSTORE_PATH (alias: $KEY_ALIAS)"
  read_secret "Choose keystore password"
  STORE_PASS="$REPLY_SECRET"
  export STORE_PASS
  read -r -p "Certificate name [Podcast App]: " CN
  CN="${CN:-Podcast App}"
  CN="${CN//,/ }" # commas would break the X.500 name

  mkdir -p "$(dirname "$KEYSTORE_PATH")"
  chmod 700 "$(dirname "$KEYSTORE_PATH")"
  # PKCS12 has one password for the store and the key, so KEY_PASSWORD = STORE_PASS.
  keytool -genkeypair -v \
    -storetype PKCS12 \
    -keystore "$KEYSTORE_PATH" \
    -alias "$KEY_ALIAS" \
    -keyalg RSA -keysize 4096 \
    -validity 10000 \
    -dname "CN=$CN" \
    -storepass:env STORE_PASS \
    -keypass:env STORE_PASS
  chmod 600 "$KEYSTORE_PATH"
fi

echo "Uploading secrets to $REPO ..."
base64 -w0 "$KEYSTORE_PATH" | gh secret set KEYSTORE_BASE64 --repo "$REPO"
printf '%s' "$STORE_PASS"  | gh secret set KEYSTORE_PASSWORD --repo "$REPO"
printf '%s' "$STORE_PASS"  | gh secret set KEY_PASSWORD --repo "$REPO"
printf '%s' "$KEY_ALIAS"   | gh secret set KEY_ALIAS --repo "$REPO"
echo
gh secret list --repo "$REPO"
echo
echo "Certificate SHA-256 fingerprint (useful for Firebase/Google sign-in):"
keytool -list -v -keystore "$KEYSTORE_PATH" -alias "$KEY_ALIAS" -storepass:env STORE_PASS 2>/dev/null \
  | grep -m1 'SHA256' || echo "  (run: keytool -list -v -keystore $KEYSTORE_PATH)"
unset STORE_PASS REPLY_SECRET

cat <<EOF

Done. The next CI run and release will be signed with this key.

BACK UP NOW, in a secure place (password manager / cloud drive):
  - $KEYSTORE_PATH
  - the keystore password
If you lose either, no future build can update the installed app:
everyone would have to uninstall (and lose app data) to install again.
Do NOT commit the .jks to git.
EOF
