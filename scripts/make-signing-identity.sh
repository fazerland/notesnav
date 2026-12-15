#!/bin/sh
# Creates a self-signed code-signing identity, "NotesNav Local Signing", in the login keychain.
# build-app.sh signs with it, so macOS keeps NotesNav's Accessibility and Automation grants across rebuilds.
# Run once per Mac. Only codesign may use the key. Remove it with:
#   security delete-identity -c "NotesNav Local Signing" ~/Library/Keychains/login.keychain-db
set -eu
NAME="NotesNav Local Signing"
if security find-identity -p codesigning | grep -q "\"$NAME\""; then echo "$NAME already exists."; exit 0; fi
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -days 3650 -config "$TMP/cert.cnf" 2>/dev/null \
    || { echo "openssl could not create the certificate" >&2; exit 1; }
PASS="$(openssl rand -hex 16)"
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" -out "$TMP/id.p12" -passout "pass:$PASS" -legacy 2>/dev/null \
    || openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" -out "$TMP/id.p12" -passout "pass:$PASS"
security import "$TMP/id.p12" -k ~/Library/Keychains/login.keychain-db -P "$PASS" -T /usr/bin/codesign
echo "Created $NAME."
echo "If you publish releases signed with it, back it up now: see \"Back up the identity\" in docs/architecture.md."
