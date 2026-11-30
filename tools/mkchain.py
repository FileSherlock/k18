#!/usr/bin/env python3
"""Test helper: make a compact ECDSA test chain that fits the strict image-size limit.

Usage: mkchain.py DIR [NAME]     (default NAME: k2.test)
Writes DIR/server.key, DIR/server.pem (leaf + intermediate) and DIR/ca.pem (the root), with
the leaf and intermediate needed to exercise certificate-chain handling. The suite uses
this compact chain so its fixture remains below the 18,000-byte system-image cap. Build
and test with it like this:

    make B=build-real CERT=DIR && B=build-real CERT=DIR ./measure.sh

Longer public certificate chains count toward the same image limit and may be rejected by
the build. IPv6 has very little remaining space under the cap, so a non-default chain may
not fit in an IPv6 image.

A chain from a public CA goes into a directory the same way, just without ca.pem (clients
then use their own root stores).
"""
import datetime
import os
import sys

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID


def cert(subject, pub, issuer, issuer_key, issuer_pub, days, ca, extra=()):
    now = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(days=1)
    b = (x509.CertificateBuilder().subject_name(subject).issuer_name(issuer).public_key(pub)
         .serial_number(x509.random_serial_number())
         .not_valid_before(now).not_valid_after(now + datetime.timedelta(days=days))
         .add_extension(x509.BasicConstraints(ca=ca, path_length=None), critical=True)
         .add_extension(x509.KeyUsage(not ca, False, False, False, False, ca, ca, False, False), critical=True)
         .add_extension(x509.SubjectKeyIdentifier.from_public_key(pub), critical=False)
         .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(issuer_pub), critical=False))
    for ext in extra:
        b = b.add_extension(ext, critical=False)
    return b.sign(issuer_key, hashes.SHA256())


def main(directory, host="k2.test"):
    os.makedirs(directory, exist_ok=True)
    root_key, mid_key = ec.generate_private_key(ec.SECP256R1()), ec.generate_private_key(ec.SECP256R1())
    leaf_key = ec.generate_private_key(ec.SECP256R1())
    root_name = x509.Name([x509.NameAttribute(NameOID.ORGANIZATION_NAME, "K18"),
                           x509.NameAttribute(NameOID.COMMON_NAME, "Root")])
    mid_name = x509.Name([x509.NameAttribute(NameOID.ORGANIZATION_NAME, "K18"),
                          x509.NameAttribute(NameOID.COMMON_NAME, "Intermediate")])
    root = cert(root_name, root_key.public_key(), root_name, root_key, root_key.public_key(), 7300, True)
    mid = cert(mid_name, mid_key.public_key(), root_name, root_key, root_key.public_key(), 3650, True)
    leaf = cert(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, host)]), leaf_key.public_key(), mid_name,
                mid_key, mid_key.public_key(), 90, False, [
                    x509.SubjectAlternativeName([x509.DNSName(host)]),
                    x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH])])
    pem = serialization.Encoding.PEM
    with open(f"{directory}/server.key", "wb") as f:
        f.write(leaf_key.private_bytes(pem, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    with open(f"{directory}/server.pem", "wb") as f:
        f.write(leaf.public_bytes(pem) + mid.public_bytes(pem))
    with open(f"{directory}/ca.pem", "wb") as f:
        f.write(root.public_bytes(pem))
    print(f"{directory}: leaf {len(leaf.public_bytes(serialization.Encoding.DER))} bytes,"
          f" intermediate {len(mid.public_bytes(serialization.Encoding.DER))} bytes, for {host}")


if __name__ == "__main__":
    main(*sys.argv[1:3])
