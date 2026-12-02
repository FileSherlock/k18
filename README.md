# k18

k18 turns a folder of static files into an x86-64 operating system that serves them
over HTTPS: 17 KB of system with the files behind it, in one image. Its own boot
sector, long mode, virtio-net driver, ARP, TCP, TLS 1.3 and as much HTTP as a static
site needs, all in assembly.

```bash
./k18 pack site/ -n example.org                   # -> build-example.org/os.bin and disk.img
./k18 run build-example.org                       # try it in QEMU: https://127.0.0.1:8443/
```

On a server (`--rescue` starts your host's rescue system; this is Hetzner's, others are
in `docs/server.md`; add `--first` the first time):

```bash
./k18 publish site/ 203.0.113.7 -n example.org --san www.example.org --hsts 31536000 \
  --rescue 'hcloud server enable-rescue --ssh-key KEY NAME && hcloud server reset NAME'
```

This gets a Let's Encrypt certificate if there is none or it is due, packs the site,
writes the image over the server's disk and boots it. The image gets its address by
DHCP, so it is not tied to the server. The key is made where `k18` runs and kept only
on the server's disk. `ci/publish.yml` is a workflow template for a separate site
repository (not enabled here).
[docs/server.md](docs/server.md) covers hosts, deployment boundaries, recovery and release
evidence.

Several servers: HAProxy at the edge, configured by `tools/haproxy.py`, holds the public
certificate; backends serve plain HTTP on port 80, packed with `--plain80`. See
[docs/server.md](docs/server.md#balancing-several-servers).

## What you get

- **Small.** With the one-file `www/` site the system is 17,083 bytes with DHCP, 16,601
  with a fixed IPv4 address, 17,771 with IPv6 (a release-assurance build; certificates
  vary it slightly). No build may pass 18,000 bytes; larger path tables and
  certificate chains use that room. Your files follow, each stored as the response it
  is sent as, with gzip and brotli forms where smaller.
- **Nothing to break into.** No kernel, shell, file system, accounts, login or outgoing
  connections. The only parsers are for a TLS record and a request line. No executable
  page holds a constant, the key, a certificate or your files, and nothing writable
  (packets, stack) can be executed; a test checks the page tables. No fault handlers: a
  fault resets the machine.
- **Secure TLS.** TLS 1.3 only, X25519, ECDSA P-256, AES-128-GCM. A fresh key and nonce
  per handshake, forward secrecy for every connection. Curve arithmetic and ciphers do
  not branch on or index with secrets, checked with Valgrind with every secret
  undefined. Passes Project Wycheproof's vectors and tlsfuzzer (1,300 conversations).
  Randomness: a per-processor AES-128 CTR_DRBG seeded and reseeded from `rdrand`;
  repeated hardware output traps, and a failing source cannot produce output from a
  reseed. Port 80 only redirects.
- **Cheap connections.** 128 bytes per TLS connection, whatever the file: sent data is
  not stored but rebuilt from the image if lost. A SYN from an address that does not
  answer costs nothing; a client that vanishes mid-file is dropped within a minute or two.
- **Fast.** On a Hetzner cx23 (2 shared vCPUs): 13,200 to 14,300 new TLS 1.3 connections
  a second, more than three times nginx with BoringSSL; 105,000 to 125,000 small pages a
  second on kept connections, against nginx's 34,000; large files at 1.2 GB/s, a quarter
  more than nginx. Over narrow, long or lossy paths a large file takes about as long as
  from a Linux sender, short queues excepted. [bench/README.md](bench/README.md).
- **Reproducible.** An image without its key is the same bytes for whoever builds it.
  Each build writes what it is to `OUT/made`; `tools/repro.sh` rebuilds the system from
  the source, that file and the certificates and compares.
- **Clunky on purpose.** Content and certificate are in the image: a change is a new
  image, written from the rescue system, with a minute or two of downtime. Nothing
  renews itself: run `./k18 publish --if-due` daily; it acts in the certificate's last
  month. One site per server, one IPv4 address from DHCP (and IPv6 if given one: `-6`),
  GET and HEAD only, requests up to 4 KB, no ranges, TLS 1.3 clients only. The only
  request headers read are Accept-Encoding and If-None-Match.

It needs a 64-bit processor with rdrand, AES-NI, PCLMULQDQ, SSE4.1, BMI2 and ADX (Intel
since Broadwell, AMD since Zen), BIOS, UEFI (without Secure Boot) or GRUB, and a
virtio-net card: a cloud server, or QEMU.

A work in progress. `CLAUDE.md` has the rules and current state; `docs/` the internals,
commands (`docs/commands.md`: every test and tool), server setup and pitfalls.

## Development

```bash
make                 # build/os.bin and build/disk.img from www/ (first build makes cert/)
./measure.sh         # boot in QEMU, fetch with curl (certificate verified), hostile client
make test            # crypto against pyca/cryptography and the model in tools/ec.py
tools/suite.sh       # all 86 regression runs
```

By hand:

```bash
qemu-system-x86_64 -machine q35 -accel kvm -cpu host -smp 2 -m 256 -nodefaults -display none \
  -drive file=build/disk.img,format=raw,if=none,id=d0 \
  -device virtio-scsi-pci -device scsi-hd,drive=d0 \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:8443-:443,hostfwd=tcp:127.0.0.1:8080-:80 -device virtio-net-pci,netdev=n0
curl --cacert build/ca.pem https://127.0.0.1:8443/
curl http://127.0.0.1:8080/
```

`build*/` and `cert*/` hold the server's private key and are not in git.
