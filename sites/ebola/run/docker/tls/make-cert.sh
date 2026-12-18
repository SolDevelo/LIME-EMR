#!/bin/sh
# Makes the site's self-signed TLS certificate once and prints the SHA-256 of its public key (SPKI), which tablets pin.
# Usage: make-cert.sh <dir>   (env TLS_SAN_IPS: optional space-separated IPs for the certificate's subjectAltName)
# Idempotent: an existing matching key + certificate is kept; a partial or mismatched pair is an error (fails closed).
set -eu
d=${1:?usage: make-cert.sh <dir>}
mkdir -p "$d"; chmod 755 "$d"
key=$d/server.key; crt=$d/server.crt; t=$(mktemp -d); trap 'rm -rf "$t"' EXIT

spki() {  # $1 = certificate -> upper-case hex SHA-256 of its DER public key
  openssl x509 -in "$1" -pubkey -noout > "$t/pub.pem"
  openssl pkey -pubin -in "$t/pub.pem" -outform DER > "$t/pub.der"
  [ -s "$t/pub.der" ] || { echo "make-cert: empty public key" >&2; exit 1; }
  openssl dgst -sha256 -r "$t/pub.der" > "$t/dgst"
  h=$(cut -d' ' -f1 < "$t/dgst" | tr 'a-f' 'A-F')
  case $h in
    E3B0C44298FC1C149AFBF4C8996FB92427AE41E4649B934CA495991B7852B855|'') echo "make-cert: bad digest" >&2; exit 1 ;;
  esac
  echo "$h"
}

if [ -f "$key" ] && [ -f "$crt" ]; then
  openssl pkey -in "$key" -pubout > "$t/a.pem"
  openssl x509 -in "$crt" -pubkey -noout > "$t/b.pem"
  cmp -s "$t/a.pem" "$t/b.pem" || { echo "make-cert: server.key does not match server.crt" >&2; exit 1; }
  echo "Existing certificate kept."
elif [ -f "$key" ] || [ -f "$crt" ]; then
  echo "make-cert: partial certificate state in $d (only one of server.key / server.crt)" >&2; exit 1
else
  san=""
  for ip in ${TLS_SAN_IPS:-}; do san="${san:+$san,}IP:$ip"; done
  (umask 077
   if [ -n "$san" ]; then
     openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -subj /CN=buendia-site -addext "subjectAltName=$san" \
       -keyout "$t/key" -out "$t/crt" 2>"$t/err"
   else
     openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -subj /CN=buendia-site -keyout "$t/key" -out "$t/crt" 2>"$t/err"
   fi) || { echo "make-cert: openssl failed (TLS_SAN_IPS='${TLS_SAN_IPS:-}'):" >&2; cat "$t/err" >&2; exit 1; }
  chmod 644 "$t/crt"
  mv "$t/key" "$key"; mv "$t/crt" "$crt"
  echo "New certificate made."
fi
h=$(spki "$crt")
printf 'Server key SHA-256: %s\n' "$h" > "$d/fingerprint.txt"; chmod 644 "$d/fingerprint.txt"
cat "$d/fingerprint.txt"
