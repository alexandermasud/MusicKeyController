#!/usr/bin/env bash
set -euo pipefail

CERT_NAME="MusicKeyController Local Signer"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning | grep -qF "\"$CERT_NAME\""; then
    echo "Signeringsidentiteten '$CERT_NAME' finns redan i Nyckelhanteraren."
    exit 0
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

cat > "$TMP_DIR/openssl.cnf" <<EOF
[ req ]
default_bits = 2048
prompt = no
default_md = sha256
distinguished_name = dn
x509_extensions = v3_codesign

[ dn ]
CN = $CERT_NAME

[ v3_codesign ]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

# Use Apple's system LibreSSL so the PKCS#12 container is directly compatible with Keychain.
/usr/bin/openssl req -x509 \
    -newkey rsa:2048 \
    -nodes \
    -keyout "$TMP_DIR/key.pem" \
    -out "$TMP_DIR/cert.pem" \
    -days 3650 \
    -config "$TMP_DIR/openssl.cnf" >/dev/null 2>&1

/usr/bin/openssl pkcs12 -export \
    -out "$TMP_DIR/identity.p12" \
    -inkey "$TMP_DIR/key.pem" \
    -in "$TMP_DIR/cert.pem" \
    -name "$CERT_NAME" \
    -passout pass:musickeylocal

echo "Importerar lokalt signeringscertifikat i Nyckelhanteraren..."
echo "(macOS kan fråga efter ditt inloggningslösenord för att lita på certifikatet.)"

security import "$TMP_DIR/identity.p12" \
    -k "$KEYCHAIN" \
    -P "musickeylocal" \
    -T /usr/bin/codesign

security add-trusted-cert \
    -r trustRoot \
    -p codeSign \
    -k "$KEYCHAIN" \
    "$TMP_DIR/cert.pem"

echo "Klart! '$CERT_NAME' är nu redo att användas."
