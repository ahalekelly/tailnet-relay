#!/usr/bin/env bash
# Checks both relay paths and the DoT responder end to end, as the phone uses them.
source "$(dirname "$0")/common.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
installed=$(openssl x509 -in "$STATE/tls/server.crt" -noout -fingerprint -sha256)
serves_installed() {
  local served
  served=$(openssl s_client -connect "$1" -servername "$RELAY_HOST" -verify_return_error -verify_hostname "$RELAY_HOST" \
    -cert "$STATE/ca/client.pem" -key "$STATE/ca/client.key" </dev/null 2>/dev/null |
    openssl x509 -noout -fingerprint -sha256) || fail "$1: TLS handshake for $RELAY_HOST failed"
  [[ $served == "$installed" ]] || fail "$1: serves a certificate other than $STATE/tls/server.crt"
}
relay_fetch() {
  curl -sS -o /dev/null --max-time 10 --proxy-http2 --proxy "https://$RELAY_HOST" --resolve "$RELAY_HOST:443:$1" "${@:2}" "$CHECK_URL"
}

"${TS[@]}" funnel status --json | jq -e --arg a "$PUBLIC_ADDR" '.TCP["443"].TCPForward == $a' >/dev/null ||
  fail "Funnel does not forward port 443 to $PUBLIC_ADDR"
public_ip=$(dig +short @1.1.1.1 "$RELAY_HOST" A | head -1)
[[ $public_ip ]] || fail "public DNS has no address for $RELAY_HOST"

for ip in "$LAN_ADDRESS" "$public_ip"; do
  serves_installed "$ip:443"
  relay_fetch "$ip" --proxy-cert "$STATE/ca/client.pem" --proxy-key "$STATE/ca/client.key" ||
    fail "$ip: no response from $CHECK_URL through the relay"
  relay_fetch "$ip" 2>/dev/null && fail "$ip: relay accepted a request without a client certificate"
  echo "ok: relay at $ip"
done

serves_installed "$LAN_ADDRESS:853"
[[ $(dig +short +tls +tls-ca +tls-hostname="$RELAY_HOST" -p 853 @"$LAN_ADDRESS" "$RELAY_HOST" A) == "$LAN_ADDRESS" ]] ||
  fail "DoT responder did not answer $RELAY_HOST with $LAN_ADDRESS"
echo "ok: DoT responder at $LAN_ADDRESS:853"
