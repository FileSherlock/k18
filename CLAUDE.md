# k18: a folder of static files as an HTTPS operating system

An x86-64 OS in assembly (`src/os.asm` includes the rest of `src/`, one subsystem each)
that serves a static site over TLS 1.3, the site in the same image. `./k18 pack FOLDER`
makes the image, `./k18 run` boots it in QEMU, `./k18 publish FOLDER HOST` puts a site on
a machine (`./k18 deploy HOST`: an image packed here). Public at
https://github.com/k18labs/k18.

This file is rules and the present state, kept short: no history, no measurements, no
how-it-works. Those are in `docs/`, read when needed:
- `docs/commands.md`: every command, script and make variable
- `docs/internals.md`: layout, memory, addresses, IPv6, processors, TCP, tables, curves,
  records, the shortcuts that remain. Read the part you are about to change.
- `docs/server.md`: the server, getting an image onto a machine, hosts, the certificate
- `docs/pitfalls.md`: what went wrong and what was tried and rejected
- `bench/README.md`: the comparison with nginx and Caddy
- `tools/ec.py` (its docstring): the curve code's other half

## Decided with the user
- This checkout is on `main`, following `origin` (k18labs/k18); `fork` is the user's
  FileSherlock/k18. There is no `dev` branch any more. The project stays minimalistic:
  what is added is the smallest form that does its job, and nothing beside it.
- **Security can never be lowered, only raised.** Everything behind TLS is in scope:
  anything a packet can make it do. Port 80 says one public thing to everyone.
- Bytes: a feature is built to cost few and what it costs is said (`docs/commands.md`).
  The measure is connections per byte of image: a feature has to pay for its bytes.
- Scope: "a clunky, limited but fast and secure OS", the best in its niche. A new image
  for every change of content or certificate is the point, not a defect.
- TLS 1.3 only, one cipher: AES-128-GCM (ChaCha20-Poly1305 cost bytes and bought nothing).
- Not to be built: session tickets, post-quantum key exchange, TLS 1.2 (SSL Labs stays
  at A), ACME or a clock in the image, a ClientHello in two records. (SACK was on this
  list; upstream built it anyway, k18labs/k18#23.)
- The certificate chain stays at four certificates until the user says otherwise.
- Ask before removing any TLS shortcut listed in `docs/internals.md`.
- Commit and push without asking what has passed its tests below, on a branch pushed to
  `fork`. Nothing goes to `origin` or into `main` without the user's word.
- `hcloud` may create, reset and delete servers, for trials only, every command with
  `HCLOUD_CONTEXT=k18-dev`. A load generator costs by the hour: delete it, then
  `hcloud server list`.
- Tests run on 1 and 2 processors.

## Where it stands
- The system part must stay under 18,000 bytes (site excluded; `make` and release CI
  check it). With the one-file `www/` site: 17,083 with DHCP, 16,601 with a fixed IPv4
  address (`IP=`, `-i`), 17,771 with IPv6 (`IP6=`, `-6`). Larger path tables and
  certificate chains add to it.
- Boots from BIOS, UEFI (`src/efi.asm`, tested with OVMF only) or GRUB; all the RAM, up
  to 4 processors, modern virtio-net. Serves GET and HEAD by path with compressed forms,
  ETag and 304, keep-alive, 400 without Host. Port 80 redirects, or with `--plain80`
  answers every request with the page at `/` (what `tools/haproxy.py` backends use).
- TCP: retransmit timer from the connection's round trip, sends within the client's
  window; every ack's SACK report is read, so what is lost in many places goes again as
  the acks come, and new segments go meanwhile. A report of a segment got twice (D-SACK)
  is no loss.
- `./k18 publish`, `deploy` and `renew` write the raw disk from a host's rescue system
  (`--grub`: beside a Linux). `ci/publish.yml` publishes on a push; its daily certificate
  check has never been seen to start on GitHub.
- Builds are reproducible: `OUT/made` says what the image is without its key;
  `tools/repro.sh` rebuilds the system from source, that file and the certificates.
  NASM 3.01.
- Memory per held connection: 24 bytes on port 80, 128 for TLS.
- Hetzner cx23 (2 shared vCPUs): 13,200 to 14,300 new TLS connections a second, 100,000
  to 120,000 requests a second on kept connections, large files at 1.2 GB/s; two to
  three times nginx.
- Passes Wycheproof, Valgrind with secrets undefined, tlsfuzzer (misses only the
  shortcuts, each named in `tools/tlsfuzz.sh`) and randomly damaged ClientHellos.

## What "secure" means here
A validating client gets server authentication, confidentiality, integrity and forward
secrecy against a network attacker, and no packet makes the server leak its key:
- a fresh X25519 secret, ECDSA nonce and server random per handshake, from a
  per-processor AES-128 CTR_DRBG seeded from `rdrand`, updated after each request and
  reseeded every 64. Each raw hardware qword is compared with the one before
  (`rand_hw`): a repeat traps, a source that never succeeds stalls the reseed
- ECDSA nonces are made 64 at a time per processor, each used once (`stock`). A nonce
  used twice gives the key away
- the key exists only in the image and, on a machine written from its rescue system, in
  the last 64 KiB of its disk. `build*/` and `cert*/` hold it, are not in git and are
  for their owner's eyes only; so is /boot/k18.bin with `--grub`
- a machine in its rescue system is sent nothing secret until it has signed with the key
  of a certificate known to be its own (`k18`: `proves`; `--first`: there is none)
- a client record is read only after its AEAD tag verified, compared in constant time
- only code is executed and it is never written; nor is the site. An executable page
  holds code and nothing else of the image (no constant, key, certificate or site byte)
  and nothing a loader left. Everything a packet can fill is non-executable
- a segment is used only if it is where its connection is (sequence number) and its ack
  is one the client can have sent; a RST ends a connection only at the number our acks
  said
- a fault ends the machine on every processor: each has an empty interrupt table
- a connection's key seals 2^24 records (takes at most 2^32 - 2), then it is closed
- nothing of a request is reflected in an answer
- curve arithmetic, table lookups and ciphers never branch on or index with a secret;
  an X25519 share that makes the shared secret zero is refused
- attacker-controlled lengths and indices are bounded
- nothing is traded for forward secrecy: no reused key shares, no derived secrets
- an address is taken only from a DHCP answer to the question being asked, and from
  nobody while none is asked

## Workflow
Tests can't share the machine: one suite at a time, nothing beside it, and no change to
the source or a test script while it runs.
- Every change: `./measure.sh` (ten seconds).
- Crypto or `tools/ec.py`: `make test` (model, then asm), `make outside`, `make ct`
  (`tools/outside.sh fetch` once first).
- Handshake, records, what a bad packet gets: `unshare -Urn tools/tlsfuzz.sh` (3 min).
- Whose segment a segment is (`tcp.est`, `.odd`, a RST's in `.slot`):
  `unshare -Urn ./tap.sh python3 tools/acktest.py`, and the lossy and reordered runs.
- `dhask`, `dhsend`, `dhcp` or what `tcp` passes them: `unshare -Urn tools/dhcptest.sh`
  a few times, once with `real`.
- `tcp6`, `nd`, `prf6`, `find`, `tcp_seg`, `drain`:
  `B=build-site6 unshare -Urn ./tap.sh python3 tools/v6test.py` and the suite's `*6*` runs.
- `k18`: `tools/k18test.sh` and `unshare -Urn tools/hosttest.sh` (2.5 min; a made-up
  machine, not what a host does).
- `tools/gen.py`, `tools/pack.py`, `tools/made.py`, the Makefile: `tools/repro.sh`.
- Anything else: `tools/suite.sh` (87 runs, 20 min); also `SMP=1` after touching what
  processors share or how the machine starts.
- Boot or the polling loops: `measure.sh` with `DEBUG=1` and `LIFE=` images too
  (`DEBUG=1` fails at port 80's page: its page is the counters).
- `start`, page tables, `tramp`, `codend`, `src/boot.asm`, `src/efi.asm`,
  `tools/mkdisk.py`, how the Makefile finds `DELTA`: `tools/wxtest.sh`, again with
  `EFI=1`, and once through QEMU's `-kernel`. After `src/efi.asm` or `tools/mkdisk.py`
  also an image over 32 MiB both ways, and CR0, CR4, EFER from QEMU next to a BIOS start's.
- `.resend`, `.tx`, `sendseg`, `tcp_send`, timers, handshake buffers, cookie rules: the
  lossy runs 16 times each and the site test under loss a few times (bugs there show
  once in thousands).
- What lets segments go (`C_CW`, the window, what counts as lost):
  `B=build-site-notso unshare -Urn ./tap.sh python3 tools/sacktest.py`, and
  `tools/bneck.sh` over a few paths next to the last commit's image, without TSO and
  with it; a path that looks slow also from a Linux sender (docs/pitfalls.md).
- If make reports a hot routine's jump on a 32-byte boundary:
  `tools/jcc.py build/os.lst mask ROUTINE`, and the new mask after `HOT`.
- Then a real machine for anything that could differ there, and `bench/` from a load
  generator for anything that could change behaviour under load, on a server made for it.
- A claim about the machine is checked on the machine (QEMU's monitor, a packet
  capture), not read from the docs. A new behaviour gets a test that fails without it.
