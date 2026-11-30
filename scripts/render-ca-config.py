#!/usr/bin/env python3
"""Render step-ca configuration using externally generated CA certificates."""

import argparse
import base64
import json
import re
from pathlib import Path


def read_certificate(path: Path) -> bytes:
    contents = path.read_bytes()
    if b"-----BEGIN CERTIFICATE-----" not in contents:
        raise ValueError(f"{path} does not contain a PEM certificate")
    return contents


def read_private_key(path: Path) -> bytes:
    contents = path.read_bytes()
    if b"PRIVATE KEY-----" not in contents:
        raise ValueError(f"{path} does not contain a PEM private key")
    return contents


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fqdn", required=True, help="DNS name served by the CA")
    parser.add_argument("--root", required=True, type=Path, help="Root CA certificate PEM")
    parser.add_argument("--intermediate", required=True, type=Path, help="Intermediate CA certificate PEM")
    parser.add_argument("--key", required=True, type=Path, help="Intermediate CA private key PEM")
    parser.add_argument("--dns-suffix", required=True, help="Only allow certificates for this DNS suffix")
    parser.add_argument("--output", required=True, type=Path, help="Output ca.json path")
    args = parser.parse_args()

    for argument, value in (("--fqdn", args.fqdn), ("--dns-suffix", args.dns_suffix)):
        if not re.fullmatch(r"[A-Za-z0-9.-]+", value) or "." not in value:
            parser.error(f"{argument} must be a valid-looking DNS name")

    try:
        root_certificate = read_certificate(args.root)
        read_certificate(args.intermediate)
        read_private_key(args.key)
    except (OSError, ValueError) as error:
        parser.error(str(error))

    roots = base64.b64encode(root_certificate).decode("ascii")
    config = {
        "root": "/home/step/certs/root_ca.crt",
        "crt": "/home/step/certs/intermediate_ca.crt",
        "key": "/home/step/secrets/intermediate_ca_key",
        "address": ":9000",
        "dnsNames": [args.fqdn],
        "db": {
            "type": "badgerv2",
            "dataSource": "/home/step/db",
        },
        "authority": {
            "policy": {
                "x509": {
                    "allow": {
                        "dns": [args.dns_suffix, f"*.{args.dns_suffix}"],
                    },
                    "allowWildcardNames": True,
                },
            },
            "claims": {
                "minTLSCertDuration": "5m",
                "defaultTLSCertDuration": "24h",
                "maxTLSCertDuration": "2160h",
            },
            "provisioners": [
                {"type": "ACME", "name": "acme"},
                {
                    "type": "X5C",
                    "name": "x5c",
                    "roots": roots,
                    "claims": {
                        "defaultTLSCertDuration": "24h",
                        "maxTLSCertDuration": "2160h",
                    },
                },
            ],
        },
    }

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(config, indent=2) + "\n", encoding="utf-8")
    args.output.chmod(0o600)


if __name__ == "__main__":
    main()
