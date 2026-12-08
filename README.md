# tailnet-ios-relay

Lets an iPhone reach services on a Tailscale tailnet with the Tailscale VPN switched off, to save battery.

A configuration profile turns on iOS's built-in Network Relay for the tailnet's domain. iOS then sends connections to tailnet hosts through an HTTP/2 CONNECT proxy, [networkrelay2tailscale](https://github.com/lstoll/networkrelay2tailscale), running on a home server that is on the tailnet. All other traffic goes direct, and other devices keep using Tailscale as usual.

## How it works

- **Away from home**, the phone reaches the relay through [Tailscale Funnel](https://tailscale.com/kb/1223/funnel) on a Tailscale node of its own, `RELAY_NODE`, run as a second userspace `tailscaled` on the server.
- **On the home Wi-Fi**, the profile's DNS payload asks a DNS-over-TLS responder on the server for the relay's name. The answer is the server's LAN address, where a second relay instance listens, so traffic stays on the LAN.
- The phone authenticates with a client certificate from a private CA. The relay serves a P-384 Let's Encrypt certificate.
- The relay dials tailnet hosts from the server (`NR_DIRECT_DIAL`), so anyone holding the phone's certificate reaches everything the server can. Upstream calls this mode development-only. Its alternative, a tailnet node per device, is in the upstream README.

| Piece | Where |
| --- | --- |
| Containers `tailnet-relay-public`, `tailnet-relay-lan`, `tailnet-relay-dns` | `compose.yaml`, managed with `./compose` |
| The relay node's `tailscaled` | `tailnet-relay-tailscaled.service` (systemd user unit) |
| Certificate renewal | `tailnet-relay-renew.timer` runs `renew.sh` |
| Keys, certificates, node state | `~/.local/state/tailnet-relay/` |

## Setup

You need a Linux server on the tailnet with Docker (run through `sudo`), `tailscale`, `jq`, `dig`, `curl`, `openssl` and [uv](https://docs.astral.sh/uv/). Funnel must be allowed in the tailnet policy file (the `funnel` node attribute).

1. `cp config.example.env config.env` and fill it in.
2. Create an auth key (admin console → Settings → Keys) and save it to a file.
3. Run `./install.sh <auth-key-file>`, then trash the key file. The script creates the device CA and the phone's identity, logs in the relay node, gets the certificate, starts the containers, enables renewal and runs `./check.sh`. Running it again is safe.
4. Run `uv run make-profile.py`, AirDrop the profile it writes to the phone, and install it under Settings → General → VPN & Device Management. The profile contains the phone's private key, so trash your copy afterwards; the script can rebuild it.

`./check.sh` tests both relay paths and the DNS responder as the phone uses them. `./uninstall.sh` removes everything, keys included; afterwards delete the relay node on the admin console's Machines page.

## Certificate renewal

`tailnet-relay-renew.timer` runs `renew.sh` daily between 3 and 4 am. [lego](https://go-acme.github.io/lego/) decides whether the certificate is due: when about a third of its lifetime is left, or sooner if Let's Encrypt asks. Only then does lego's pre-hook point the Funnel at lego's TLS-ALPN-01 listener. `renew.sh` always points it back at the relay, even when lego fails. The script checks the new certificate (trusted chain, hostname, P-384), installs it and recreates the containers, because the relay and CoreDNS read it only at startup. Then it runs `check.sh`. The phone loses the relay for a second or two while the containers restart.

On failure, the unit triggers `OnFailure=job-failed@%n.service`. Provide that template unit to get notified, or remove the line.

## Gotchas

- iOS never relays traffic for the relay's own hostname. So the relay needs a node name of its own: if it used the server's name, the phone couldn't reach the server's services. If the name was already taken, Tailscale appends `-1`, and `RELAY_NODE` must match.
- The same rule lets the DNS payload use the relay's name as its DoT server name without looping through the relay. The payload applies only on `HOME_SSID`. Everywhere else the name resolves publicly to Funnel.
- `tailscale cert` and the relay's built-in ACME client only issue P-256 keys ([tailscale/tailscale#22893](https://github.com/tailscale/tailscale/issues/22893)), so lego gets the P-384 certificate. Funnel forwards raw TCP, which is why the challenge needs Funnel pointed at lego.
- iOS rejects OpenSSL 3's default PKCS#12 encryption, so `install.sh` uses 3DES with a SHA-1 MAC.
- The profile must use System scope. With User scope, the relay connection goes out without the client identity.

## Latency

Median time to first byte from an iPhone to an HTTPS server on the tailnet, in milliseconds, measured December 2026:

| Path | New connection | Warm connection |
| --- | --- | --- |
| Cellular, relay | 200–250 | 82–96 |
| Cellular, Tailscale VPN | 281 | 83 |
| Home Wi-Fi, LAN relay | 28 | 5 |
| Home Wi-Fi, Tailscale VPN | 31 | 6 |
| Home Wi-Fi, relay through Funnel | 168 | 57 |

The last row shows why the home path uses the LAN.
