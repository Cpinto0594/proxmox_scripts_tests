#!/bin/bash
# Exports the full Technitium config to $1/technitium.zip (default /sdcard/technitium).
# Runs inside the Backrest container as a hook before each backup. A non-zero exit stops the backup.
# The zip holds Technitium's users and auth config: treat it as a secret.
set -euo pipefail
umask 077

: "${TECHNITIUM_URL:?not set}" "${TECHNITIUM_TOKEN:?not set}"
DEST="${1:-/sdcard/technitium}"
mkdir -p "$DEST"
TMP="$(mktemp "$DEST/.export.XXXXXX")"
trap 'rm -f "$TMP"' EXIT

# The token goes in through stdin so it doesn't show up in the process list.
printf 'header = "Authorization: Bearer %s"\n' "$TECHNITIUM_TOKEN" |
  curl -sSf --max-time 120 -K - -o "$TMP" \
    "$TECHNITIUM_URL/api/settings/backup?zones=true&allowedZones=true&blockedZones=true&dnsSettings=true&logSettings=true&authConfig=true&apps=true&scopes=true"

# API errors come back as JSON with HTTP 200, so check that this is really a zip.
if [ "$(head -c 2 "$TMP" | tr -d '\0')" != "PK" ]; then
  echo "Technitium did not return a zip (check the token and its permissions):" >&2
  head -c 300 "$TMP" | tr -d '\0' >&2
  exit 1
fi

# mktemp creates 0600, which also masks any ACL inherited from $DEST (read-only access for a user).
chmod 640 "$TMP"
mv "$TMP" "$DEST/technitium.zip"
echo "exported $(wc -c < "$DEST/technitium.zip") bytes to $DEST/technitium.zip"
