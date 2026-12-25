#!/usr/bin/env bash
# Our own certificate, so macOS sees every version as the same app and keeps the Accessibility permission (docs/adr/0016).
#   scripts/signing.sh make FOLDER   makes a new certificate and a password for it in FOLDER; run once, on the owner's Mac
#   scripts/signing.sh use           puts CERTIFICATE (base64) with CERTIFICATE_PASSWORD in a keychain of its own and
#                                    prints the identity for FLISK_CONTROL_SIGN_IDENTITY; for the release job
#   scripts/signing.sh test          proves on this Mac that two different builds are one app to macOS
set -euo pipefail
cd "$(dirname "$0")/.."
name="Flisk Control (self-signed)"

make() {
  local dir="$1"; mkdir -p "$dir"; chmod 700 "$dir"
  [[ ! -e "$dir/certificate.p12" ]] || { echo "There is already a certificate in $dir." >&2; exit 1; }
  (
    umask 077
    cat > "$dir/request.cnf" <<CNF
[req]
distinguished_name = who
x509_extensions = use
prompt = no
[who]
CN = $name
[use]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
    /usr/bin/openssl rand -hex 24 > "$dir/password.txt"
    /usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -days 7300 -nodes -config "$dir/request.cnf" -keyout "$dir/key.pem" -out "$dir/certificate.pem" 2> /dev/null
    /usr/bin/openssl pkcs12 -export -name "$name" -inkey "$dir/key.pem" -in "$dir/certificate.pem" -out "$dir/certificate.p12" -passout "file:$dir/password.txt"
    /usr/bin/base64 -i "$dir/certificate.p12" -o "$dir/certificate.txt"
  )
}

use() {
  local dir keychain pass
  dir="$(mktemp -d)"; keychain="$dir/sign.keychain-db"; pass="$(/usr/bin/openssl rand -hex 24)"
  (umask 077; printf '%s' "$CERTIFICATE" | /usr/bin/base64 -D > "$dir/certificate.p12")
  {
    security create-keychain -p "$pass" "$keychain"
    security set-keychain-settings -lut 3600 "$keychain"
    security unlock-keychain -p "$pass" "$keychain"
    security import "$dir/certificate.p12" -k "$keychain" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign
    security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$keychain"
    security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
  } > /dev/null
  security find-identity "$keychain" | awk '/[0-9]+\) [0-9A-F]{40}/ { print $2; exit }'
}

try() {
  local dir="build/signing-test"; mkdir -p "$dir"; local keys; keys="$(mktemp -d)/keys"
  make "$keys"
  CERTIFICATE="$(cat "$keys/certificate.txt")" CERTIFICATE_PASSWORD="$(cat "$keys/password.txt")"; export CERTIFICATE CERTIFICATE_PASSWORD
  local id; id="$(use)"; [[ -n "$id" ]] || { echo "FAIL no identity" >&2; exit 1; }
  for n in 1 2; do
    printf 'import ApplicationServices\nprint("version %s", AXIsProcessTrusted())\n' "$n" > "$dir/main.swift"
    swiftc "$dir/main.swift" -o "$dir/app$n"
    codesign --force -s "$id" -i si.flisk.control.signingtest "$dir/app$n"
    codesign -d -r- "$dir/app$n" 2> /dev/null | sed -n 's/^designated => //p' > "$dir/requirement$n"
    codesign -dvvv "$dir/app$n" 2>&1 | grep '^CDHash=' > "$dir/hash$n"
  done
  echo "macOS knows both builds by: $(cat "$dir/requirement1")"
  ! cmp -s "$dir/hash1" "$dir/hash2" || { echo "FAIL the two builds are the same file" >&2; exit 1; }
  [[ -s "$dir/requirement1" ]] && cmp -s "$dir/requirement1" "$dir/requirement2" || { echo "FAIL the two builds are two apps to macOS" >&2; exit 1; }
  codesign --verify -R="$(cat "$dir/requirement1")" "$dir/app2" || { echo "FAIL version 2 does not meet what version 1 was allowed by" >&2; exit 1; }
  echo "ok   two different builds are one app to macOS"
}

case "${1:-}" in
  make) make "${2:?Give a folder for the certificate.}"; echo "Made. Keep $2 private: whoever has it can sign an app that macOS takes for ours." ;;
  use) use ;;
  test) try ;;
  *) sed -n '2,7p' "$0"; exit 1 ;;
esac
