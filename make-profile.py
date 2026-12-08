# /// script
# requires-python = ">=3.12"
# dependencies = ["python-dotenv"]
# ///
"""Writes the iPhone configuration profile to the state directory: the phone's
PKCS#12 identity, a Relay payload that uses it for the tailnet's domain, and a
DNS payload that, on the home Wi-Fi only, resolves the relay's name to its LAN
address through the DoT responder. The profile holds the phone's private key
and its password: AirDrop it to the phone and don't leave it served anywhere.
"""
import os
import plistlib
import uuid
from pathlib import Path

from dotenv import dotenv_values

config = dotenv_values(Path(__file__).parent / "config.env")
state = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "tailnet-relay"
relay_host = f"{config['RELAY_NODE']}.{config['TAILNET']}"
ident = config["PROFILE_ID"]
cert_uuid = str(uuid.uuid4()).upper()

profile = {
    "PayloadType": "Configuration",
    "PayloadVersion": 1,
    "PayloadIdentifier": ident,
    "PayloadUUID": str(uuid.uuid4()).upper(),
    "PayloadDisplayName": "Tailnet relay",
    "PayloadDescription": f"Routes {config['TAILNET']} through the network relay at {relay_host}, reached over the LAN on home Wi-Fi.",
    # With User scope the relay connects without the identity.
    "PayloadScope": "System",
    "PayloadContent": [
        {
            "PayloadType": "com.apple.security.pkcs12",
            "PayloadVersion": 1,
            "PayloadIdentifier": ident + ".identity",
            "PayloadUUID": cert_uuid,
            "PayloadDisplayName": "Tailnet relay device identity",
            "PayloadCertificateFileName": "tailnet-relay.p12",
            "PayloadContent": (state / "ca/client.p12").read_bytes(),
            "Password": (state / "ca/p12.pass").read_text().strip(),
        },
        {
            "PayloadType": "com.apple.relay.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": ident + ".relay",
            "PayloadUUID": str(uuid.uuid4()).upper(),
            "PayloadDisplayName": "Tailnet relay",
            "Relays": [{"HTTP2RelayURL": f"https://{relay_host}/", "PayloadCertificateUUID": cert_uuid}],
            "MatchDomains": [config["TAILNET"]],
        },
        {
            "PayloadType": "com.apple.dnsSettings.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": ident + ".dns",
            "PayloadUUID": str(uuid.uuid4()).upper(),
            "PayloadDisplayName": "Relay LAN shortcut",
            # iOS never sends traffic for the relay's own name through the
            # relay, so the DoT connection to that name cannot loop.
            "DNSSettings": {
                "DNSProtocol": "TLS",
                "ServerName": relay_host,
                "ServerAddresses": [config["LAN_ADDRESS"]],
                "SupplementalMatchDomains": [relay_host],
            },
            "OnDemandRules": [
                {"Action": "Connect", "InterfaceTypeMatch": "WiFi", "SSIDMatch": [config["HOME_SSID"]]},
                {"Action": "Disconnect"},
            ],
        },
    ],
}
out = state / "profile.mobileconfig"
out.touch(mode=0o600)
out.write_bytes(plistlib.dumps(profile, fmt=plistlib.FMT_XML))
print(out)
