#!/bin/zsh
# Makes "Toolbelt Local Signing", a certificate that lives only in this Mac's
# login keychain. build.sh signs with it when there's no Toolbelt Code Signing
# or Apple Development certificate. Every build then has the same signature,
# so macOS asks for permissions (Accessibility, Screen Recording) once, not
# after each rebuild as with ad hoc signing. Never use it for a release.
set -euo pipefail
name="Toolbelt Local Signing"
keychain="${1:-$HOME/Library/Keychains/login.keychain-db}"

if security find-identity -p codesigning "$keychain" 2>/dev/null | grep -q "\"$name\""; then
  exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=%s\n[ext]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' "$name" > "$work/ext.cnf"
openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/ext.cnf" \
  -keyout "$work/key.pem" -out "$work/cert.pem" 2>/dev/null
pass=$(openssl rand -hex 16)
openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" -out "$work/id.p12" -passout "pass:$pass" 2>/dev/null
security import "$work/id.p12" -k "$keychain" -P "$pass" -T /usr/bin/codesign >/dev/null
echo "made the \"$name\" certificate in your login keychain, so permissions survive rebuilds."
echo "If macOS asks to let codesign use it, enter your Mac password and choose Always Allow."
