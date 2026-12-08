#!/usr/bin/env bash
# Gets the relay's Let's Encrypt certificate, or renews it when lego says it is
# due, then installs it and recreates the containers, which read it only at
# startup. Run daily by tailnet-relay-renew.timer.
source "$(dirname "$0")/common.sh"

# Funnel passes raw TLS through, so lego's TLS-ALPN-01 listener can only take
# the challenge while Funnel points at it. lego's pre-hook flips Funnel only
# when a certificate is actually being issued; this script always flips it back.
trap 'funnel_to "$PUBLIC_ADDR"' EXIT
# `tailscale cert` issues only P-256 keys (tailscale/tailscale#22893), hence lego.
sudo docker run --rm --network host --user "$(id -u):$(id -g)" \
  -v "$STATE/lego:/data" -v "$TS_SOCKET:/run/tailscaled.sock" -v /usr/bin/tailscale:/usr/local/bin/tailscale:ro \
  goacme/lego:v5.9.0 run --path /data --accept-tos --domains "$RELAY_HOST" --key-type EC384 \
  --preferred-chain "ISRG Root X2" --no-random-sleep --tls --tls.address "$LEGO_ADDR" \
  --pre-hook "/usr/local/bin/tailscale --socket=/run/tailscaled.sock funnel --bg --yes --tcp=443 tcp://$LEGO_ADDR"
funnel_to "$PUBLIC_ADDR"

crt=$STATE/lego/certificates/$RELAY_HOST.crt
cmp -s "$crt" "$STATE/tls/server.crt" && exit 0

openssl verify -untrusted "$crt" "$crt" >/dev/null || { echo "$crt does not chain to a trusted root" >&2; exit 1; }
openssl x509 -in "$crt" -noout -checkhost "$RELAY_HOST" | grep -q 'does match' || { echo "$crt is not for $RELAY_HOST" >&2; exit 1; }
openssl x509 -in "$crt" -noout -text | grep -q 'NIST CURVE: P-384' || { echo "$crt does not have a P-384 key" >&2; exit 1; }
install -m 600 "${crt%.crt}.key" "$STATE/tls/server.key"
install -m 600 "$crt" "$STATE/tls/server.crt"
compose up -d --force-recreate
./check.sh
