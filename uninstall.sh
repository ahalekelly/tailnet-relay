#!/usr/bin/env bash
# Removes everything install.sh set up and trashes the keys and node state.
# Runs every step even if one fails, and exits non-zero if any did.
source "$(dirname "$0")/common.sh"
set +e
rc=0
run() { "$@" || { echo "FAILED: $*" >&2; rc=1; }; }
UNITS=~/.config/systemd/user

# Logout expires the relay node's key, which ends its Funnel. The node stays
# listed as expired: remove it on the admin console's Machines page.
run "${TS[@]}" logout
run compose down --rmi all
run sudo docker rmi goacme/lego:v5.9.0
run systemctl --user disable --now tailnet-relay-renew.timer tailnet-relay-tailscaled.service
run trash "$UNITS"/tailnet-relay-{renew.timer,renew.service,tailscaled.service} "$STATE"
run systemctl --user daemon-reload
exit $rc
