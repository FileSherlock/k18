#!/usr/bin/env python3
"""Generate a provider-neutral HAProxy config for k18 HTTP backends."""

import argparse
import ipaddress
import os
import re
import sys
from pathlib import Path


WEIGHT_MIN = 1
WEIGHT_MAX = 256
DNS_LABEL = re.compile(r"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$", re.I)
HEALTH_PATH = re.compile(r"^/[A-Za-z0-9._~!$&'()*+,;=:@%/-]*$")


def domain_name(value):
    if not value or len(value) > 253 or value.endswith("."):
        raise argparse.ArgumentTypeError("domain must be a DNS name without a trailing dot")
    try:
        ascii_name = value.encode("idna").decode("ascii")
    except UnicodeError as exc:
        raise argparse.ArgumentTypeError("invalid domain name") from exc
    if len(ascii_name) > 253 or any(not DNS_LABEL.fullmatch(label) for label in ascii_name.split(".")):
        raise argparse.ArgumentTypeError("invalid domain name")
    return ascii_name.lower()


def backend(value):
    """Parse HOST[=WEIGHT]; port is intentionally fixed to private HTTP/80."""
    if value.count("=") > 1:
        raise argparse.ArgumentTypeError("backend must be ADDRESS[=WEIGHT]")
    address, sep, weight_text = value.partition("=")
    try:
        weight = int(weight_text) if sep else 1
    except ValueError as exc:
        raise argparse.ArgumentTypeError("backend weight must be an integer") from exc
    if not WEIGHT_MIN <= weight <= WEIGHT_MAX:
        raise argparse.ArgumentTypeError(f"backend weight must be {WEIGHT_MIN}..{WEIGHT_MAX}")
    if not address or any(ord(ch) < 33 or ord(ch) == 127 for ch in address):
        raise argparse.ArgumentTypeError("invalid backend address")
    try:
        parsed = ipaddress.ip_address(address)
        # HAProxy requires brackets around IPv6 in an address:port pair.
        rendered = f"[{parsed.compressed}]" if parsed.version == 6 else str(parsed)
    except ValueError:
        try:
            name = address.encode("idna").decode("ascii")
        except UnicodeError as exc:
            raise argparse.ArgumentTypeError("invalid backend address") from exc
        if len(name) > 253 or any(not DNS_LABEL.fullmatch(label) for label in name.split(".")):
            raise argparse.ArgumentTypeError("backend must be an IPv4, IPv6, or DNS address")
        rendered = name.lower()
    return rendered, weight


def health_path(value):
    if len(value) > 1024 or not HEALTH_PATH.fullmatch(value) or "//" in value:
        raise argparse.ArgumentTypeError("health path must be an absolute URL path without whitespace or control characters")
    return value


def haproxy_quote(value):
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in value):
        raise ValueError("path contains a control character")
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def build_parser():
    parser = argparse.ArgumentParser(
        description="Generate HAProxy configuration for TLS termination and private k18 HTTP backends."
    )
    parser.add_argument("-n", "--domain", required=True, type=domain_name, help="public DNS name served by the proxy")
    parser.add_argument("-c", "--certificate", required=True, help="HAProxy PEM file containing the public certificate and private key")
    parser.add_argument("-b", "--backend", required=True, action="append", type=backend, metavar="ADDRESS[=WEIGHT]", help="private backend address on port 80; repeat per server (weight 1..256, default 1)")
    parser.add_argument("--health-path", default="/", type=health_path, help="backend path expected to return HTTP 200 (default: /)")
    parser.add_argument("-o", "--output", help="write config to this file instead of stdout")
    return parser


def validate_paths(args, parser):
    cert = Path(args.certificate)
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in args.certificate):
        parser.error("certificate path cannot contain control characters")
    try:
        if not cert.is_file() or not os.access(cert, os.R_OK):
            parser.error(f"certificate is not a readable file: {args.certificate}")
    except OSError as exc:
        parser.error(f"cannot access certificate path: {exc}")
    if args.output:
        output = Path(args.output)
        if any(ord(ch) < 32 or ord(ch) == 127 for ch in args.output):
            parser.error("output path cannot contain control characters")
        if output.resolve() == cert.resolve():
            parser.error("output path must not overwrite the certificate")
        parent = output.parent if str(output.parent) else Path(".")
        if not parent.is_dir():
            parser.error(f"output directory does not exist: {parent}")
        if output.exists() and not output.is_file():
            parser.error(f"output path is not a regular file: {output}")


def render(args):
    cert = haproxy_quote(str(Path(args.certificate).resolve()))
    lines = [
        "global",
        "    log stdout format raw local0",
        "",
        "defaults",
        "    mode http",
        "    log global",
        "    option httplog",
        "    timeout connect 5s",
        "    timeout client 30s",
        "    timeout server 30s",
        "",
        "frontend k18_http",
        "    bind :80",
        "    http-request redirect scheme https code 301",
        "",
        "frontend k18_https",
        f"    bind :443 ssl crt {cert}",
        "    default_backend k18_servers",
        "",
        "backend k18_servers",
        "    balance roundrobin",
        f"    option httpchk",
        f"    http-check send meth GET uri {args.health_path} ver HTTP/1.1 hdr Host {args.domain}",
        "    http-check expect status 200",
    ]
    for index, (address, weight) in enumerate(args.backend, 1):
        lines.append(f"    server k18_{index} {address}:80 check inter 2s fall 3 rise 2 weight {weight}")
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)
    validate_paths(args, parser)
    config = render(args)
    if args.output:
        try:
            Path(args.output).write_text(config, encoding="utf-8", newline="\n")
        except OSError as exc:
            parser.error(f"cannot write output: {exc}")
    else:
        sys.stdout.write(config)


if __name__ == "__main__":
    main()
