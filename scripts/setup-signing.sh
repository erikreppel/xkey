#!/bin/zsh
set -eu
identity="XKey Local Development"
keychain="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$identity" "$keychain" >/dev/null 2>&1; then
    echo "The XKey signing certificate already exists in the login keychain."
    exit 0
fi

umask 077
signing_dir="$(mktemp -d)"
trap 'rm -rf -- "$signing_dir"' EXIT

/usr/bin/openssl req -new -newkey rsa:3072 -nodes -x509 -sha256 -days 3650 \
    -subj "/CN=$identity" -addext 'basicConstraints=critical,CA:FALSE' \
    -addext 'keyUsage=critical,digitalSignature' -addext 'extendedKeyUsage=codeSigning' \
    -keyout "$signing_dir/key.pem" -out "$signing_dir/cert.pem"
export XKEY_IMPORT_PASSWORD="$(/usr/bin/openssl rand -hex 24)"
/usr/bin/openssl pkcs12 -export -name "$identity" -passout env:XKEY_IMPORT_PASSWORD -macalg sha1 \
    -inkey "$signing_dir/key.pem" -in "$signing_dir/cert.pem" -out "$signing_dir/identity.p12"
security import "$signing_dir/identity.p12" -k "$keychain" -f pkcs12 -P "$XKEY_IMPORT_PASSWORD" -x -T /usr/bin/codesign
