# Commands

Every command, script and make variable. When to run which: CLAUDE.md, "Workflow".

## `./k18`

Full usage: the comment at the top of `./k18`; on the machine: docs/server.md. All it
makes is its owner's only (umask 077).

- `pack FOLDER [-n NAME] [--san NAME]... [-i IP] [-6 IP6] [-c CERTDIR] [-o OUT] [--plain80]
  [--hsts SECONDS] [--cache SECONDS] [--header 'Name: value'] [--no-compress]`: OUT/os.bin
  and OUT/disk.img, options saved in OUT/pack.conf. No `-i`: DHCP. Port 80 redirects to
  https://NAME/ unless `--plain80`. Every name in the certificate (`--san`) gets the site;
  pack warns of names CERTDIR's certificate lacks.
- `run [OUT] [-p PORT]`: boots it in QEMU (https://127.0.0.1:8443/, http://127.0.0.1:9443/).
- `publish SITE HOST -n NAME [pack's options] [--rescue 'COMMAND'] [--boot 'COMMAND']
  [--disk DEVICE] [--first] [--if-due] [--days N] [--email ADDRESS] [--staging]`: the
  machine boots its rescue system, proves it holds the key of the certificate the site
  served, and hands over the key and certificate at the end of its disk. If none, or the
  certificate expires within N days (30), lacks a name or is untrusted, Let's Encrypt
  gives a new pair. SITE is packed, written over the disk and booted; nothing is kept
  locally. `--if-due`: nothing while the site is up with a certificate valid over N days
  (`ci/publish.yml`). `--first`: nothing to prove itself with yet.
- `deploy HOST [OUT] [--rescue ..] [--boot ..] [--disk ..] [--first]`: those last steps
  for an image packed here; the machine must hold OUT's key.
- `deploy HOST [OUT] --grub [--persist] [--reset 'COMMAND']`: OUT/os.bin beside the
  server's Linux, started by GRUB (docs/server.md, "Beside a Linux").
  `tools/deploy.sh [root@]HOST [--reset ..]` does this for `$B/os.bin` (build-hz).
- `renew HOST [OUT] [--rescue .. [--boot ..] [--disk ..] [--first] | --grub --reset ..]
  [--days N] [--force] [--dry-run] [--email ADDRESS] [--staging]`: if OUT's certificate
  expires within N days (30), a new key and request made here, certbot answering on port
  80 of the rescue system (or the Linux), OUT repacked from pack.conf and booted; no
  certificate: the old image again. Else nothing (for cron). `--force`: anyway (the
  private CA's lasts to 2049). `--dry-run`: stop before the server is touched.
  `--staging`: Let's Encrypt's test server; the final check fetches unverified.

`--rescue`, `--boot` and `--reset` are run by the local shell as the user running k18:
fixed, reviewed commands only, never built from network data, pull-request text or other
untrusted input.

## HAProxy

`python3 tools/haproxy.py -n DOMAIN -c PROXY_PEM -b ADDRESS[=WEIGHT]... [--health-path
PATH] [-o FILE]`: a provider-neutral HAProxy configuration (stdout without `-o`). One
`-b` per backend, weight 1..256 (1); health path `/`. PROXY_PEM: chain and matching key.
HAProxy redirects HTTP to HTTPS, ends TLS, checks and balances backends' HTTP on port 80:
pack each `--plain80` and deploy it alone (docs/server.md, "Balancing several servers").
It validates its inputs and only writes; it touches no host or HAProxy.

## Building

- `make`: `src/os.asm` into `build/os.bin` and `build/disk.img` with the site of `www/`.
  The disk (`tools/mkdisk.py`): the `src/boot.asm` boot sector and a partition with the
  image and `src/efi.asm`, for BIOS and UEFI. Assembled twice: once to find where code
  ends (`build/os.sizing`), then loaded `DELTA` bytes above 1 MiB so it ends on a page
  (`build/delta`, `-DDELTA=n`, which `nasm` by hand needs; docs/internals.md, "Memory").
- Variables: `B` output directory (scripts read it from the environment too), `CERT`
  certificate directory, `NAME` the name of a generated certificate (`SAN='a b'` more),
  `IP` fixed address, `IP6` IPv6 address, `SITE` folder, `P80=redirect`, and for every
  file `HSTS=s`, `CACHE=s` (600), `HEADERS='Name: value'`, `COMPRESS=0` (no compressed
  copies). The last five reach the packer through the environment so quotes survive
  (make still expands `$`). Only address, names, site and its settings are dependencies:
  after other changes, `make -B`.

## Size

The system part of `os.bin` (without the site and the disk) must be under 18,000 bytes;
`make` (`size-check`) and CI check it for each site and build. The chain and the site's
path table count: check the actual `CERT` and `IP6` before deploying.
`python3 tools/sizes.py build/os.lst`: bytes per routine. With the one-file `www/`,
measured: 17,083 with DHCP, 16,601 with `IP`, 17,771 with `IP6` (229 to spare: a compact
certificate); the chain makes these vary a little. A byte saved in front of `vm`, the
first routine `HOT` places, is one more of padding until they are 32: measure all three.

## Reproducible builds

- Every build writes `OUT/made` (no secret): commit, assembler, defines, site.inc's
  numbers, chain hash, how the site was packed, hashes of the image without its key
  (system, site, both). `./k18 pack` prints the hashes.
- `make KEYLESS=1` (or `KEYLESS=1 ./k18 pack ... -c DIR`, DIR with only server.pem):
  the image without the key; it differs only in the key's 32 bytes.
- `tools/repro.sh system MADE CHAIN.pem`: rebuilds the system part of someone's image
  from their `made` and the chain their server shows (`openssl s_client -showcerts`) and
  says whether it matches. Needs the assembler `made` names (NASM 3.01).
- `tools/repro.sh` (seconds; suite's `repro`): two builds under different folder, umask,
  time zone, locale and file order are identical; the keyless one differs in 32 bytes;
  the system rebuilt from `made` matches.

## Packing

`tools/pack.py FOLDER OUT` (run by `make`): each file as its full response, found by a
hash table of paths.
- A folder's `index.html` is served at the folder's name with a slash; without it, a
  redirect. `404.html` for unknown paths. Dot names left out except `.well-known`.
- Each file has a 304 (ETag: 16 hex digits of a hash of the response), gzip and brotli,
  each with its own ETag and 304. A compressed form stays if it saves a record and a
  tenth (brotli: a record against gzip too, if that stays; where brotli alone stays, a
  client that takes only gzip gets the file as it is). Brotli from the Python module,
  libbrotlienc or the command, else gzip only.
  `Vary: Accept-Encoding` on files with more than one form.
- The 404 has every header but Cache-Control. A folder's redirect, the 405 and the 400
  have HSTS; port 80 none.
- OUT/site.json: what each path must return (tests); OUT/page80.bin: port 80's response.

## Running images

- `EFI=1` before anything that starts QEMU: UEFI (OVMF from `/usr/share/ovmf/OVMF.fd` or
  `OVMF`; suite's `measure_efi`, `site_efi`). KVM if /dev/kvm exists; `KVM=0` emulates
  (read when `tools/vm.sh` is sourced).
- `unshare -Urn ./tap.sh COMMAND`: a tap in a throwaway user and network namespace; the
  guest is 10.0.2.15, from its image or `tools/dhcpd.py`, which tap.sh starts.
  `DHCPD='COMMAND'` another server, `DHCPD=none` none (`STATIC=1`: fixed address, wait
  for it). Also: `DELAY=20` ms to the guest, `REORDER=25` % to the guest overtake,
  `MON=path` QEMU's monitor on a unix socket (`info registers`, `xp /16xw ADDRESS`),
  `LOSS`, `MTU`, `SMP`, `MEM` as in the load test.
- `tools/pcap.py FILE CLIENT_IP [PORT]`: one connection from a capture, a line a packet.
- `tools/tlsprobe.sh HOST[:PORT] [CAFILE]`: a scanner's questions one at a time (each
  version, TLS 1.3 suite and key share group) and the server's answers.

## Tests

- `tools/suite.sh [JOBS] [name...]`: everything below (87 runs, twenty minutes, 4 at a
  time; logs in `$LOGS`, named on the last line). `SMP=1`/`SMP=4` for other than 2
  processors. One failed connection is a FAIL. On a loaded host `raw1m_20k` can time out
  a few in a million: rerun it alone (`tools/suite.sh 1 raw1m_20k`) before believing it.
- `./measure.sh` (ten seconds): builds, boots, checks with curl: chain and name, new and
  kept connections, AES-128-GCM, "handshake failure" for ChaCha20 or AES-256 only, a
  P-256 key share, port 80, an unknown path, HEAD, refusal without our CA. Then
  `tools/abuse.py`: forged, replayed, truncated records and bad ClientHellos ignored;
  every ClientHello rule has its alert; other methods 405; a record without content
  type closes; split and pipelined requests on port 80. Guest 443 is 127.0.0.1:`PORT`
  (8443), 80 `HPORT` (PORT + 1000). Reads `NAME`, `SITE`, `P80`, `HSTS` like make.
- `./browsers.sh`: Firefox and Chrome trusting our CA in throwaway profiles (no
  certificate error flags in Chrome's net-log), Chrome refusing without it. After any
  TLS, certificate, TCP or HTTP change.
- `tools/k18test.sh`: `./k18 pack`, `run` and `renew` without a server (a self-signed
  certificate from elsewhere, HSTS, a header of its own, port 80's redirect).
- `unshare -Urn tools/hosttest.sh` (two and a half minutes; `host`): `publish`, `deploy`,
  `renew` against a simulated machine (disk a file, rescue system this shell with tools
  replaced, ssh a script, boot a QEMU). 28 checks. `V=1` shows the tool's output.

### Site test

`tools/sitetest.sh [quick]`, or `unshare -Urn tools/sitetest.sh tap [quick]` with
`LOSS=3`, `REORDER=25`, `MTU=600`, `SMP=n`: an image with `tools/mksite.py`'s site (57
files around every record boundary, names needing escapes, a folder, a 1.5 MiB file, one
that only brotli shortens);
`tools/sitecheck.py` checks every path with many clients: GET and HEAD, small segments,
slow readers, every Accept-Encoding spelling, every ETag form, unknown paths, other
methods, no Host, requests in pieces or over 4 KB, half-closes, vanishing clients.
`NOTSO=1` image never asks for TSO (tap uses it, QEMU's user network not); `SUITES=`
what clients offer; `ONLY=text` checks with that in their name; `BIG=n` MiB large file;
`NOBUILD=1` existing image; `GONE=1` (tap; `site_gone`, three minutes): a client vanishes
mid-file, the RST must come 50 to 170 s later, and one that only stopped reading still
gets its file. `HOST=a.b.c.d PORT=443 B=build-hz python3 tools/sitecheck.py quick`:
against a server.

### Network tests

A bare script, or `...`, runs as `unshare -Urn ./tap.sh COMMAND`; variables go in front.

- `./taprunc.sh [PER] [BASE_PORT] [W]`: the load test. `tools/tapc.c` (epoll, OpenSSL,
  verifying chain and name) opens PER connections from each of W addresses (10.0.2.32
  up, W ≤ 32) at once and fetches over each at the end. Before `unshare`: `LOSS=1` (%
  each way), `MTU=n`, `TIMEOUT=10` (60 s for a fetch if not given; 200 s with `LOSS`: a
  Linux client whose SYN was lost asks again after 3, 6, 12 and 24 s), `SUITES=`,
  `NOMARK=1` (no fetches between),
  `PLAIN=1 INFLIGHT=64` (port 80), `SMP=n` (2), `MEM=n` MiB (256), `KEX=P-256:X25519`
  (a HelloRetryRequest each), `V6=1` (IPv6; also for `sitetest.sh tap`: the `*6*` runs).
- `build/rawc N [W]` (`gcc -O2 -o build/rawc tools/rawc.c`): the scale test. N plain
  connections from raw packets, W in flight (512; thousands overflow the guest's ring on
  purpose), each opened and fetched, then all again; prints resets and timeouts.
  `MEM=4096` for more memory. Run twice in one VM, returning clients must count as new.
- `make B=build-small CAP=1024`, then `B=build-small ... python3 tools/churn.py [HELD]
  [LOOPS]`: connections ending five ways free their slots. `FLOOD=n`: packets from
  nonexistent clients (`tools/flood.py`) take none. With `IDLE=0`, quiet ones may be
  replaced.
- `make B=build-small-idle1 CAP=1024 IDLE=1`, then `B=build-small-idle1 ...
  tools/idletest.py` (three minutes; `idle`): with port 80's table full, new connections
  replace quiet ones, not the 32 that kept talking.
- `tools/acktest.py` (seconds; `ack`): segments in a client's name that are not its, on
  80 and 443: MSS below 216, acks for unsent data, far sequence numbers, returning
  ports, RSTs off by one. A connection with 21 of them sent into it must still work.
  Without these rules 15 of its checks failed.
- `B=build-site-notso ... tools/sacktest.py` (seconds; `sack`): a client made of frames
  asks for the large file and says what one with losses would, an ack at a time: what
  goes again (a hole with three segments reported beyond it, each once, also in several
  places and side by side), what does not (reports of a segment got twice, what a
  report already sent), and that new segments go while a loss is mended. Without these
  rules 8 of its checks failed.
- `unshare -Urn tools/dhcptest.sh` (a minute; `dhcp`, `dhcp_smp4`): the DHCP client
  against `tools/dhcptest.py`: retries with new IDs, ignores malformed answers and ones
  not to its question, takes only the offering server's yes for the offered address,
  renews at half the lease, handles a NAK, survives 13,000 damaged answers. `real` (80 s;
  `dhcp_dnsmasq`): against dnsmasq. `static_*` runs: `IP=10.0.2.15`, no DHCP server.
- `unshare -Urn tools/racetest.sh 1` (`2`, `3`; `race*`): images built `RACE=n`, two
  processors racing for a slot; the loser gets nothing.
- `B=build-site6 ... tools/v6test.py` (seconds; `v6`): `IP6=fd00:15::15`, frame by frame:
  neighbour discovery, SYNs for us and not, a file in 1,220-byte records, 3,000
  malformed frames.
- `B=build-site DELAY=300 ... tools/rtttest.py` (15 s; `rtt`): over 300 ms without loss
  nothing is sent twice.
- `SMP=3 MON=/tmp/k18mon ... tools/cputest.py` (`cpus3`): exactly the processors taking
  no frames are halted.
- `tools/bneck.sh`: a way of `BDELAY` ms each way (25) with `BLOSS` % lost (0) and
  `BREORDER` % overtaking with `BGAP` (5), `BSEED`, and at its end a bottleneck of
  `BRATE` Mbit/s (20) with a queue of `BQUEUE` packets (60) of its own; fetches a large
  file, reports time and drops. An image with `NOTSO=1` sends a segment a frame; one
  with TSO sends what the card would, a frame of segments at once (netem then loses and
  reorders whole frames). `CAP=file` captures, `tools/tl.py file` prints a timeline.
  `tools/bnecktest.sh`: two paths with time limits (`bneck`). `unshare -Urn
  tools/bnecklin.sh FILE`: what a Linux sender takes over the same path (`CC=cubic` or
  `reno`, `QD=fq` for a paced one).

### Fuzzing and outside vectors

`tools/outside.sh fetch` gets what these need into `ext/` (`EXT`; not in git).
- `make outside` (a second): Wycheproof's X25519, AES-128-GCM, HMAC-SHA256; RFC 6979's
  P-256 signatures; OpenSSL for edge-case nonces (`test/outside.py`).
- `make ct` (ten seconds): the host build under Valgrind with every secret undefined;
  six planted violations must be caught (`test/ct.c`).
- `unshare -Urn tools/tlsfuzz.sh [NAME...]` (three minutes): 30 tlsfuzzer TLS 1.3
  scripts, 1,300 conversations; the server must serve after each, and one may fail only
  where `tools/tlsfuzz.sh` names the shortcut. `tools/tlsfuzz.py SCRIPT -h HOST -p
  PORT`: one.
- `tools/hellofuzz.py [N] [SEED]` (tap, a minute; `hellofuzz`): 20,000 damaged
  ClientHellos; a real client must connect after every 500.
- `tools/rawtest.py [SEED]` (tap, seconds; `rawframes`): 3,200 frames malformed below
  TCP; the machine survives.

### Unit tests

- `make test`: `tools/ec.py`, `test/test_select.py`, the asm crypto (`-DHOST`,
  `test/test_asm.c`, `test/test_crypto.py`) against pyca/cryptography and the model,
  `build/test_csum` (checksum against a byte-wise reference, lengths 1–2048, odd tails,
  carry wrap; the helper is in the host object only), `test_bench_request`.
- `make bench`: that object timed natively: one multiplication, one record, 20-, 32- and
  1,460-byte checksums. Isolated timings, no CI threshold.

## Test-only make variables

- `ISNTOP=n ISNBITS=b`: fix the top b bits (12) of every ISN, to cross 2^31 or 2^32
  (`*isn*`, `site_wrap*`).
- `KEYLIFE=n`, `STLIFE=n`: a key seals 2^n records; a client may send 2^n (`site_keylife`).
- `WXTEST=n` (`tools/wxtest.sh`, `wx`): one thing that must stop the machine: 1-5 and
  9-11 what the page tables forbid (writing code or site, executing the stack, the first
  and last `ret` byte in the site, a packet buffer, just past the code, what a loader
  left); 12 the processor start page is empty; 6 and 7 a fault on the first and another
  processor; 8 a repeating random generator. `WXOPEN=1` the control. `WXPAD=1`: 64 more
  bytes of code, for an image that would sit at exactly 1 MiB.
- `WIN=n` initial congestion window (10). `NOTSO=1` a segment a frame. `BIGSH=n` 2^n TSO
  buffers per processor (3; 0 or 1 tests waiting for the device). `RACE=n` stalls what
  two processors do to each other (`tools/racetest.sh`).
- `CAP=n` at most n slots per connection table. `IDLE=n` a connection quiet over n × 64 s
  may be replaced (64). `TSHARE=n` the TLS table gets 1/2^n of memory (3).
- `DEBUG=n`, `DHMAX=n`, `LIFE=n`: Debugging.

## Benchmarks

- `tools/bench.c` (`gcc -O2 -o build/bench tools/bench.c tools/bench_request.c -lssl
  -lcrypto`): P processes, W connections each, T seconds; each connects, handshakes,
  fetches `KA` times, is reset and made again. `DST=ip:port`, `PLAIN=1`, `KA=1000000`
  (kept connections), `SUITES`, `KEX` (`'*X25519MLKEM768:*X25519'` is a browser's),
  `CA=file` to verify, `TIMEOUT` (10 s), `BENCH_METHOD=HEAD`, `BENCH_PATH=/docs/`,
  `BENCH_HEADERS='Accept-Encoding: gzip\nIf-None-Match: "tag"'` (default `GET /`).
  Prints rates, errors, timeouts, latency percentiles.
- `bench/run.sh IP`, `bench/files.sh IP [all]`, `bench/busy.sh IP ENV...` (a `DEBUG=2`
  image), `bench/hold.sh`, `bench/compare.sh BASELINE CANDIDATE` (two revisions built
  on one x86-64 host): bench/README.md.
- `.github/apt-packages.env`: the direct package versions CI and release assurance
  share; refresh them on purpose with the runner. Its image and transitive dependencies
  still change: not hermetic.
- `tools/load.py` (through slirp, `PORT=`): `hold N`, `burst K`, `seq N`, `ka N`, after
  `source tools/vm.sh; boot` with `B`, `PORT`, `IMG=$B/os.bin`.

## Debugging

- `make B=build-dbg DEBUG=1`: port 80's page ends in six 16-bit hex counters of the
  answering processor: bad frames, cycles per frame, connections refused and frames
  lost, early segments, retransmissions, RSTs sent; first two digits: processors taking
  frames minus 1, and which answered. `DEBUG=2`: counters 4 and 6 are idle turns
  (× 4,096) and time (× 2^24 cycles). `DEBUG=3`: DHCP requests sent and yeses taken;
  `DHMAX=n` caps leases at n seconds. `LIFE=n`: reset after about n minutes (at 2.1
  GHz). Not for measured or kept images.
- `python3 tools/jcc.py build/os.lst [ROUTINE...]`: jumps crossing or ending on a 32-byte
  boundary (make runs it for `HOT`). `mask ROUTINE`: start addresses where a routine has
  none, as `HOT` takes them; `fit` also shows what would lie on a boundary;
  `ROUTINE:loops` only jumps in loops.
