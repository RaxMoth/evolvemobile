#!/bin/bash
# Writes the App Store Connect key from the secret ASC_KEY_P8_BASE64 to the file $1.
# Takes the .p8 file as Base64 or as plain text and checks that it is a usable key.
# Never prints any part of the value.
set -euo pipefail
umask 077

value=$(printf '%s' "${ASC_KEY_P8_BASE64:-}" | tr -d '\r')
case "$value" in
  *"BEGIN PRIVATE KEY"*) printf '%s\n' "$value" > "$1" ;;
  *) printf '%s' "$value" | tr -d '[:space:]' | base64 --decode > "$1" 2>/dev/null || true ;;
esac

if ! openssl pkey -in "$1" -noout > /dev/null 2>&1; then
  rm -f "$1"
  echo "::error::The secret ASC_KEY_P8_BASE64 is not a .p8 key, store it again as described in Docs/RELEASE.md"
  exit 1
fi
