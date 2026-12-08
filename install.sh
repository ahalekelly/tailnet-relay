#!/usr/bin/env bash
# Sets up the relay, or brings an existing setup up to date: keys, node state
# and certificate that already exist are kept.
# Usage: install.sh [file holding a Tailscale auth key, needed only until the relay node has logged in]
source "$(dirname "$0")/common.sh"
umask 077
mkdir -p "$STATE"/{ca,tls,lego,tailscaled}

# Device CA and the phone's identity. The relay requires P-384, clientAuth,
# digitalSignature and exactly one URI SAN.
if [[ ! -f $STATE/ca/client.p12 ]]; then
  cd "$STATE/ca"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes -days 3650 \
    -keyout ca.key -out ca.pem -subj "/CN=tailnet-relay device CA" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign"
  openssl req -new -newkey ec -pkeyopt ec_paramgen_curve:P-384 -nodes -keyout client.key -subj "/CN=$DEVICE_ID" |
    openssl x509 -req -CA ca.pem -CAkey ca.key -days 3650 -out client.pem -extfile <(printf '%s\n' \
      "basicConstraints=critical,CA:FALSE" "keyUsage=critical,digitalSignature" \
      "extendedKeyUsage=clientAuth" "subjectAltName=URI:urn:lds.li:device:v1:$DEVICE_USER:$DEVICE_ID")
  # iOS rejects OpenSSL 3's default AES/PBKDF2 PKCS#12; use 3DES with a SHA-1 MAC.
  openssl rand -hex 12 > p12.pass
  openssl pkcs12 -export -inkey client.key -in client.pem -name "tailnet-relay $DEVICE_ID" \
    -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 -iter 2048 -passout file:p12.pass -out client.p12
  cd - >/dev/null
fi

mkdir -p ~/.config/systemd/user
for unit in units/*; do
  sed "s|@REPO@|$PWD|g" "$unit" > ~/.config/systemd/user/"$(basename "$unit")"
done
systemctl --user daemon-reload
systemctl --user enable --now tailnet-relay-tailscaled.service
for _ in {1..20}; do [[ -S $TS_SOCKET ]] && break; sleep 0.5; done
if [[ $("${TS[@]}" status --json | jq -r .BackendState) != Running ]]; then
  "${TS[@]}" up --hostname="$RELAY_NODE" --auth-key="file:$(realpath "$1")"
fi

./renew.sh
compose up -d
systemctl --user enable --now tailnet-relay-renew.timer
./check.sh
