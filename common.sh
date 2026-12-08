# Sourced by the scripts in this directory.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source config.env

STATE=${XDG_STATE_HOME:-$HOME/.local/state}/tailnet-relay
RELAY_HOST=$RELAY_NODE.$TAILNET
TS_SOCKET=$XDG_RUNTIME_DIR/tailnet-relay/tailscaled.sock
TS=(tailscale --socket="$TS_SOCKET")
# Funnel forwards public port 443 here; lego answers challenges on LEGO_ADDR.
PUBLIC_ADDR=127.0.0.1:10443
LEGO_ADDR=127.0.0.1:10444

compose() {
  sudo STATE="$STATE" UID_GID="$(id -u):$(id -g)" RELAY_HOST="$RELAY_HOST" PUBLIC_ADDR="$PUBLIC_ADDR" \
    docker compose --env-file config.env "$@"
}

funnel_to() {
  "${TS[@]}" funnel --bg --yes --tcp=443 "tcp://$1" >/dev/null
}
