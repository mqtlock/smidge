#!/bin/zsh
# Creates a self-signed code-signing identity in its own keychain, once.
# A stable certificate keeps macOS privacy permissions valid across rebuilds.
set -euo pipefail
DIR="$HOME/Library/Application Support/Island Signing"
KC="$DIR/island.keychain-db"
[[ -f "$KC" ]] && exit 0
umask 077; mkdir -p "$DIR"
PW=$(/usr/bin/openssl rand -hex 24); print -rn -- "$PW" > "$DIR/password"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -subj "/CN=Island Local Signing" \
  -keyout "$T/k.pem" -out "$T/c.pem" -config <(print -r -- '[req]
distinguished_name=dn
x509_extensions=v3
[dn]
[v3]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning') 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$T/k.pem" -in "$T/c.pem" -out "$T/i.p12" -passout pass:"$PW"
security create-keychain -p "$PW" "$KC"
security set-keychain-settings "$KC"
security import "$T/i.p12" -k "$KC" -P "$PW" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PW" "$KC" >/dev/null
