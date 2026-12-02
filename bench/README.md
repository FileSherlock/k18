# k18 next to nginx and Caddy

k18, nginx (with BoringSSL and with OpenSSL) and Caddy on the same 2-vCPU cloud server
type, with the same page, key and certificate.

## The machines
- Server: Hetzner cx23 in Nuremberg: 2 shared vCPUs (Xeon Skylake, 2.1 GHz), 4 GB, one
  virtio-net queue. k18 boots its image (GRUB); the others run Ubuntu 26.04 (kernel
  7.0.0-30).
- Load generator: a ccx33 in the same location (8 dedicated vCPUs), 0.4 ms away.
- Shared vCPUs: one row measured twice differs by 10 to 15% and drifts over half an
  hour. Compare two images on one server, in turn, in both orders.
- Some cx23 are AMD EPYC, with other numbers. These are from Skylakes.

## The client: `tools/bench.c`
8 processes, each with W connections in flight. Each connection does a full TLS 1.3
handshake (X25519, AES-128-GCM, no resumption), fetches the page, is reset and opened
again; with `KA=1000000` it stays open and fetches repeatedly. The certificate is not
verified (`tools/tapc.c`, which holds connections, verifies chain and name on each). It
reports connections or requests a second and the time from `connect()` to the response's
last byte (on a kept connection, from the request). A timeout is over 10 s.
`BENCH_METHOD`, `BENCH_PATH` and `BENCH_HEADERS` change the request (default: GET /, no
extra headers). Its ClientHello has one key share (250 bytes); browsers send a
post-quantum one first (1.5 KB, two segments), which one row does (`KEX='*X25519MLKEM768:*X25519'`).

`bench/run.sh IP` runs the eleven rows below, 15 s each after a second of warm-up.

`make bench` times the crypto on the host (median and spread of seven samples). The
**Native benchmark comparison** workflow (`baseline_ref`, `candidate_ref`) runs two
revisions in turn on one runner: for comparing them, not for absolute numbers.

## The servers
All serve `www/index.html` (27 bytes) with `cert-hz/` (ECDSA P-256), TLS 1.3 only,
X25519, no session tickets or cache, ports 443 and 80, no logging.
- k18: built without `DEBUG`, `KNOCK` and `LIFE`.
- nginx 1.28.3 with OpenSSL 3.5.5 (Ubuntu's `nginx-light`), `bench/nginx.conf` (a worker
  per processor, `reuseport`, backlog 65,535) and `bench/setup-nginx.sh` (limits raised,
  receive packet steering on).
- nginx 1.28.3 against BoringSSL of 2026-11-11 (`bench/build-nginx-boring.sh`), same
  configuration.
- Caddy 2.6.2 (Ubuntu's package; Go's crypto/tls), `bench/Caddyfile`.

## Results
Connections or requests a second; in brackets the median and 99th percentile in ms. "In
flight" is 8 x W. The k18 column is of 2026-11-27 (1); the others are of an earlier
night, same server type.

| | in flight | k18 | nginx + BoringSSL | nginx + OpenSSL | Caddy |
|---|---|---|---|---|---|
| HTTPS, a new connection each | 64 | 10,980 - 11,990 (5.3, 12.9) | 3,884 (15.0, 42.2) | 2,229 (26.5, 70.6) | 1,836 (34.1, 66.4) |
| | 512 | 13,620 - 14,120 (35.4, 86.6) | 3,887 (102, 347) | 2,086 (208, 571) | 1,846 (266, 508) |
| | 4,096 | 13,230 - 14,290 (277, 545) | 4,114 (850, over 2,000) | 2,199 (1,811, over 2,000) | 1,743 (over 2,000) |
| the same, two key shares as a browser sends | 512 | 12,036 (41.0, 84.0) | 3,817 (132, 337) | 2,477 (205, 460) | |
| HTTPS, connections kept (2) | 64 | 109,163 (0.56, 1.17) | 46,906 (1.27, 3.11) | 39,572 (1.54, 3.48) | 12,336 (4.36, 17.3) |
| | 512 | 130,238 (3.55, 6.83) | 48,247 (10.3, 18.4) | 36,842 (13.7, 21.3) | 8,800 (53.8, 145) |
| HTTP, a new connection each (2) | 64 | 31,658 (2.04, 3.12) | 17,487 (3.16, 9.88) | 15,550 (3.47, 11.6) | 6,808 (9.09, 20.9) |
| | 512 | 34,471 (14.0, 20.7) | 22,281 (18.1, 61.5) | 21,148 (19.6, 65.6) | 7,283 (70.5, 129) |
| | 4,096 | 34,135 (97.9, 1,066) | 21,706 (102, 1,323) | 21,940 (48.1, 1,320) | 7,780 (529, 1,441) |
| HTTP, connections kept (2) | 64 | 112,608 (0.55, 1.21) | 59,815 (1.01, 2.67) | 58,370 (1.02, 2.57) | 14,084 (3.81, 15.3) |
| | 512 | 140,754 (3.49, 6.58) | 70,560 (6.64, 16.0) | 67,621 (7.09, 16.6) | 14,427 (34.3, 69.9) |
| memory per held connection: plain, TLS | | 24 bytes, 128 bytes | 3.2 KiB, 7.1 KiB | 4.0 KiB, 25.8 KiB | not measured |
| what has to be on the disk | | 15,785 bytes (3) | 3.6 MB + a kernel (17 MB) | 9.1 MB + a kernel | 39 MB + a kernel |

(1) Lowest to highest of six runs, latencies from the middle one. The image before did
10,000 to 11,100 new TLS connections.
(2) Not k18's limit but the network path's ("What limits whom"). Every other cell is
limited by the processors.
(3) System and one page.

No errors, no timeouts except k18's 7 of 512,000 at 4,096 plain ("More in flight than
can be served"). The two nginx columns' HTTP rows are the same work: they show how much a
row moves between runs.

Per new TLS connection, of both processors' time: k18 about 300,000 cycles, nginx with
BoringSSL 1.0 million, with OpenSSL 1.9 million, Caddy 2.3 million. Most of k18's gain
is not the curves: there is no kernel and no socket layer, and a connection is 128 bytes.
On the development machine (Ryzen 7 3800X, Zen 2; `make bench`):

| | k18 | OpenSSL 3.5.5 (EVP) |
|---|---|---|
| X25519: our key share and the shared secret | 143,000 cycles | 136,000 + 118,000 |
| ECDSA P-256 signature | 65,000 | 75,000 |
| all a handshake needs | 205,000 | 329,000 |

On the server, `openssl speed`: 77,000 cycles a signature, 120,000 an X25519
multiplication. `rdrand` costs 3,530 cycles for 64 bits on Zen 2, 288 on the Skylake, 41
on an EPYC-Milan; a handshake draws twelve (a fifth of the curve work on Zen 2).

### What limits whom
- nginx and Caddy, and k18's new TLS connections: the processors (0 to 6% idle;
  for k18 a `DEBUG=2` image and `bench/busy.sh`).
- k18 otherwise: the network path, about 130,000 frames a second each way (kept
  connections level off at 130,000 to 141,000 requests, new plain ones at 35,000), with
  k18's processors 80 to 89% idle. Two load generators get the same total; k18 on one
  processor gets the same (2,400 cycles an HTTP request, 4,800 HTTPS, driver included);
  the load generator's processes are 80% idle. The limit is the host's and can't be seen
  from the guest. On a path that carried more, k18 would do several times as much.

### More in flight than can be served
4,096 in flight is more than any of the four serves in under half a second.
- k18 lets frames wait in its rings (16,384 per processor): no frame lost, none over
  10 s. At 16,384 in flight they overflow: 245 of 100,000 over 10 s, median 1.6 s.
- nginx lets them wait in the kernel's queues: median 0.85 s (BoringSSL), 1.8 s
  (OpenSSL).
- On port 80 at 4,096, 1% of connections lose a SYN on the path with every server
  (client's `nstat`, TcpExtTCPSynRetrans). k18 asks more of the path, so it alone has
  connections that lose it four times and take over 10 s (0.02% at worst). Where they
  are lost was not found.

## Files
The site of `tools/mksite.py`, `./k18 pack build-hzn/www -n IP -i IP -c cert-hz
--plain80`; `bench/files.sh`: wrk, 8 s a row, 64 kept connections unless noted. nginx
with OpenSSL, `bench/nginx.conf`, same files, on an earlier night. The large rows are
from a later night, another Skylake cx23.

wrk lists AES-256-GCM first and nginx takes it; k18 has only AES-128-GCM (browsers list
it first).

| | k18 | nginx + OpenSSL |
|---|---|---|
| the page (167 bytes), requests a second, 64 and 512 connections | 97,656 and 113,813 | 33,880 and 34,142 |
| the page to a client that has it (304) | 111,756 | |
| 14,000 bytes, wrk's order | | 26,654, 362 MB/s (AES-256-GCM) |
| 14,000 bytes, AES-128-GCM | 36,254 - 36,888 a second | 23,851, 324 MB/s |
| 1.5 MiB, wrk's order | 1.27 GB/s | 611 a second, 0.90 GB/s (AES-256-GCM) |
| 1.5 MiB, AES-128-GCM | 1.24 - 1.30 GB/s | 667 a second, 0.98 GB/s |
| the same, 8 connections | 0.89 - 1.01 GB/s | 689 a second, 1.01 GB/s |
| the same, 1 connection | 141 - 244 MB/s | 261 a second, 392 MB/s |
| 200 KB of text, uncompressed | 6,099 a second, 1.16 GB/s | |
| the same to a client that takes brotli (99 KB) | 12,025 a second | |

No request failed or took over 2 s. Over one connection nginx is 1.6 to 2.8 times as
fast; one connection's speed varies with loss.

How: the card cuts and checksums the frames (TSO; a frame holds up to 45 records, and a
lost segment is one record, rebuilt from the image; without TSO the path caps a large
file at about 166 MB/s); AES-128-GCM and GHASH four blocks at a time (1,780 cycles a
1,418-byte record on Zen 2); scaled windows; files packed compressed as well, with ETag
and 304.

### Where a jump lies
Skylake decodes a jump again each time if it crosses or ends on a 32-byte boundary (an
erratum's microcode fix): placed that way, the hot routines made new TLS connections 6%
slower there, and no slower on Zen 2. `HOT` and `tools/jcc.py` start each at an offset
where none of its jumps lies on a boundary.

### Over a distance
The sender doubles its window until something is lost (255 segments at most), halves it
then, and adds a segment per 16 KiB acknowledged, per 64 KiB once 64 KB may be in flight;
each response begins with at most 64 KB in flight, and after the first loss at most 128
KB are. What is lost is found in the client's SACK reports, every ack's, and sent again
as the acks come in, while new segments go as the reports say that others have arrived.
A report of a segment the client got twice is no loss. With TSO a frame is a third of the
window, and a ninth once something was lost. (Before, a window that doubled to
367 KB lost 91 segments at once on a narrow path and mended one a round trip; reports of
segments got twice were taken for losses, three of them halved the window and sent
another segment in vain; and after each repair all that may be in flight went at once.)

6 MiB through emulated paths (`tools/bneck.sh`: a delay, then so many Mbit/s with a
queue of so many packets), from an image without TSO, where a segment is a frame, and
from one with it; and from a Linux sender in the guest's place (`tools/bnecklin.sh`:
CUBIC and Reno, a segment a packet, plain HTTP):

| the path | without TSO | with TSO | before (without, with) | Linux |
|---|---|---|---|---|
| 20 Mbit/s, a queue of 2000 packets, 50 ms round trip | 3.0 s | 3.0 s | 3.3 s, 4.2 s | 2.9 s |
| the same, 100 ms | 3.4 s | 3.4 s | 5.9 s, 8.0 s | 3.25 s |
| 20 Mbit/s, a queue of 60, 50 ms | 3.0 s | 3.1 s | 3.3 s, 4.2 s | 2.9 s |
| 100 Mbit/s, a queue of 100, 20 ms | 0.68 s | 0.69 s | 1.2 s, 1.6 s | 0.65 s |
| 50 Mbit/s, a queue of 50, 10 ms | 1.1 s | 1.1 s | 1.2 s, 1.2 s | 1.1 s |
| 5 Mbit/s, a queue of 30, 100 ms | 11.3 s | 11.5 s | 19 to 20 s, 21 s | 11.0 s |
| 20 Mbit/s, a queue of 10, 50 ms | 3.7 s | 4.9 s | 5.6 to 6.2 s, 30 s | 4.2 to 4.7 s |
| 20 Mbit/s, a queue of 200, 50 ms, 0.25% lost | 4.9 to 7.1 s | | 5.2 to 8.3 s | 5.1 to 8.2 s |
| the same, 1% lost | 16 to 17 s | | 17 to 20 s | 17 to 19 s |
| 20 Mbit/s, 100 ms, 1% lost | 32 to 33 s | | 34 to 41 s | 29 to 36 s |
| 20 Mbit/s, a queue of 60, 50 ms, a quarter of the packets overtaking | 3.5 s | 8 to 9 s | 10 to 14 s, 35 to 45 s | 2.6 to 3.5 s |

What remains is the column with TSO where queues are short: a frame goes at once, and
until the first loss it is a third of a window that doubles. (With frames of a third
after a loss as well, the queue of 10 took 15 s, the queue of 60 3.9 s and 5 Mbit/s
13 s.) The emulation overtakes with whole frames, which is more than the sender takes
for late, and loses whole frames: those rows are left out. A Linux sender that paces,
`QD=fq`, takes 3.2 s through the queue of 10. Where 1% is lost on the way, no window
stays open, Linux's neither.

1.5 MiB on a new connection over 20 ms and 100 ms (`DELAY=n` before tap.sh): 0.24 s and
1.2 s (0.37 s and 1.8 s while the window stopped doubling at 64 KB).

## Held connections
`tools/tapc.c` from the load generator (`bench/hold.sh`; 60,000 from one address is
what the ports allow):
- k18: 60,000 TLS connections opened 256 at a time, chain and name verified, all held,
  then the page fetched over each; thirty runs, 1.8 million connections, all served but
  one the client could not start. The same with plain connections, and with the files
  image. At 24 and 128 bytes each, the server has room for 143 million and 3.8 million.
- nginx: what `MemAvailable` loses while 60,000 are held. In 3 GiB that is room for
  about 120,000 TLS connections with OpenSSL, 440,000 with BoringSSL (not tried).

## Size
- k18: boot code, driver, TCP, TLS, the two curves, the page.
- nginx + OpenSSL: nginx 1.6 MB, libssl 1.1 MB, libcrypto 6.4 MB, a 17.3 MB kernel and
  the rest of a Linux.
- nginx + BoringSSL: one 3.6 MB binary and the kernel. Caddy: 39.2 MB and the kernel.

TLS connections that can be held per KiB on disk (kernel included): k18 about 350,000
(3.8 million slots, an image of 10.8 KiB); nginx + BoringSSL about 20; nginx + OpenSSL
about 5.

## What this does not say
- nginx and Caddy are web servers (any file and header, virtual hosts, HTTP/2, logs,
  every cipher, resumption). k18 serves GET and HEAD of its own files to TLS 1.3 clients
  with an X25519 share. In `run.sh` its response was 59 bytes, nginx's 256.
- No resumption: every connection here is a full handshake, and k18 has none.
- One server type, one location, shared vCPUs, no real distance.
- The cheapest request there is (AES-128-GCM, 27 bytes, no verification). Another mix
  moves all four.
- Unikraft (needs its own hypervisor; no nested virtualisation here) and F-Stack (DPDK
  takes the only card, and ssh with it) were not measured; BoringSSL only inside nginx.

## Doing it again
1. A load generator next to the server (docs/server.md). On it: `apt-get install -y gcc
   libssl-dev`; `tools/bench.c`, `tools/bench_request.c`, `tools/tapc.c`, `www/`,
   `bench/run.sh`, `busy.sh`, `hold.sh`, and in `build/` the server's `ca.pem` and `name`
   (from `build-hz/`); `gcc -O2 -o build/bench tools/bench.c tools/bench_request.c -lssl
   -lcrypto` (tapc the same).
2. k18: build, `tools/deploy.sh`, then `./run.sh IP`. `hcloud server reset NAME` brings
   Linux back.
3. nginx: `bench/nginx.conf`, `www/index.html`, `cert-hz/server.pem` and `server.key` to
   `/root/k18bench/`, `ssh root@server 'bash -s' < bench/setup-nginx.sh`, `./run.sh IP`.
   BoringSSL: `bench/build-nginx-boring.sh` on the generator, the binary to the server,
   started as its first lines say. Caddy: its package, `bench/Caddyfile`.
4. Held: `./hold.sh tls 60000 IP`; at "all open" read the server's `/proc/meminfo`, then
   `touch /tmp/bar/go`.
5. How busy k18 is: a `DEBUG=2` image, `./busy.sh IP PLAIN=1 DST=IP:80 P=8 W=64
   KA=1000000` and the like.
6. Two k18 images in turn: `./k18 deploy IP DIR --grub --reset 'hcloud server reset
   NAME'` each, and the rows that matter between (the first two of run.sh, twice, 12 s
   each). Files: `./files.sh IP [all]` (`apt-get install wrk`); nginx's site goes to
   `/var/www/k18bench`.
7. Afterwards: remove the key from `/root/k18bench` and `/etc/nginx/k18bench` and the
   packages; delete the generator (`hcloud server delete`).
