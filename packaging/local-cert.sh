#!/bin/bash
# Creates a certificate in your login keychain, so that every build you make has the same signature
# and macOS keeps the permissions you gave to the app. Run it once. It is of no use on other computers.
# To undo: delete "Searoom Local Signing" in Keychain Access.
set -euo pipefail

name="Searoom Local Signing"
if security find-certificate -c "$name" >/dev/null 2>&1; then
  echo "\"$name\" already exists"
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
chmod 700 "$work"
cat > "$work/cert.conf" <<CONF
[req]
distinguished_name = subject
x509_extensions = extensions
prompt = no
[subject]
CN = $name
[extensions]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF
export P12_PASSWORD=$(/usr/bin/openssl rand -hex 24)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/cert.conf" -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -name "$name" -inkey "$work/key.pem" -in "$work/cert.pem" -out "$work/cert.p12" -passout env:P12_PASSWORD
# -x: the key cannot be exported again; -T: only codesign may use it.
security import "$work/cert.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$P12_PASSWORD" -x -T /usr/bin/codesign
