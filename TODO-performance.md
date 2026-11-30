# Performance TODO

Ordered by measured opportunity. Baselines are from `bench/README.md`; they are starting
points for comparison, not promised gains.

## 1. Reduce random-number generation cost on slower supported CPUs

**Status: implementation merged in PR #22; optional Zen 2 and Skylake benchmarks are deferred.**

Target: reduce the roughly 42,000 cycles of `rdrand` work per handshake measured on Zen 2,
without weakening nonce freshness or the existing stuck/repeated-output health check.

A handshake draws twelve 64-bit values. One draw costs about 3,530 cycles on Zen 2, 288 on
the Skylake cx23, and 41 on EPYC Milan. Measure where the time goes on each supported CPU,
then evaluate batching or another hardware-backed approach. Any design that adds a software
generator needs a reviewed reseed and failure model before it is used for handshake secrets.

Compare full-handshake throughput and cycles per handshake on Zen 2 and Skylake before and
after. Keep the crypto vectors and constant-time checks passing, and verify that a stalled or
repeating hardware source still prevents a handshake from using weak randomness.

## 2. Recover multiple lost segments without waiting one round trip per loss

**Status: implementation and SACK cursor field fix merged in PRs #23 and #25.** The
6 MiB, 1% loss comparison improved from a 20.75 s
baseline median to 17.68 s on ARM64 WSL/QEMU TCG; this is an emulated result, not a cx23
measurement. The cursor uses unused AES-128 client-key bytes, separate from RTT and RTO state,
so connection-slot size is unchanged. CI transfer cases pass SHA-256 checks for queue-10,
large-queue, 0.25% and 1% loss, and reordering. Target-CPU timing is deferred.

Target: shorten large-transfer completion time on lossy paths while keeping connection state
small.

Before PR #23, k18 did not use SACK. When several segments were lost in one window, it repaired
them one round trip at a time. In the current 6 MiB tests, a 20 Mbit/s path with a 200-packet queue,
50 ms round trip, and 1% loss takes 14–19 seconds. Explore SACK or another compact way to
identify missing segments and selectively rebuild them from the image.

Measure completion time and retransmissions with the existing `tools/bneck.sh` cases. Include
single-loss, multiple-loss, reordering, and no-loss controls. Keep the per-connection memory
budget explicit and confirm recovery does not resend data the client already has.

## 3. Pace large response bursts for shallow queues

**Status: emulated evaluation complete; no sender change retained. Optional cx23 validation is deferred.**

Target: reduce loss and completion time on shallow-queue paths without reducing throughput on
well-provisioned paths.

The sender does not pace large bursts. The 6 MiB test takes 34 seconds with a 10-packet queue
and 50 ms round trip, compared with 4.3 seconds at 20 Mbit/s, a 60-packet queue, and the same
round trip. Evaluate pacing or a smaller burst size using the existing bottleneck tests before
changing the send path.

Compare the shallow-queue and lossy cases with the current 64-connection large-file result
(about 1.2 GB/s on the measured cx23). Keep changes only if they improve the constrained paths
without a material regression on the high-throughput path.

ARM64 Kali WSL/QEMU TCG queue-10 runs took 34.48 and 36.67 seconds; the 36.67 s run was a clean
baseline collected after restoring the sender. An
ACK-based burst cap took 113.42 seconds; one-tick pacing took 34.75 seconds; five-tick pacing
took 46.47 seconds. These timings are emulated and the experimental runs did not include a
verified file hash, so they are directional only. None showed a queue-10 gain worth keeping.
CI includes queue-10 and large-queue no-loss controls, sparse and 1% loss cases, and queue-60
reordering as correctness and file-integrity checks. Revisit only with a pacing signal
that can distinguish path capacity from delay and queue pressure, then remeasure against the
cx23 large-file result before retaining a change.

## 4. Reduce fresh short-record AES-GCM overhead

**Status: implemented. Short one-off records prepare four GHASH powers. Longer records and
sequences that use cached sealing still use eight.**

Target: keep the measured medium and large-record gains while reducing setup cost for short,
freshly sealed records.

On an Intel Xeon 6975P-C, the H^1..H^8 implementation improved fresh 512/1024/1418-byte
records by 1.0%/6.3%/7.8% and cached records of those sizes by 13.2%/15.4%/16.4%. Fresh
64-byte and 180-byte records slowed by 11% each. Cached 64-byte records were unchanged,
while cached 180-byte records improved by 5.2%. The combined handshake benchmark changed by
-0.3%, within noise. See [the same-run benchmark](https://github.com/k18labs/k18/actions/runs/46113754716).

In x86-64 WSL on a Ryzen 7 7800X3D, each trial was compared with `64966fa` in five
alternating runs per side, all pinned to logical CPU 3. Values below are median TSC cycles
per fresh record. Image sizes use NASM 3.01 with the same certificate and site.

| Trial | Fresh 64 bytes | Fresh 180 bytes | Why it was dropped |
| --- | ---: | ---: | --- |
| Four GHASH powers below 192 bytes | 335 → 280 (−16.4%) | 531 → 484 (−8.9%) | Cached 64/180 bytes slowed by 3.2%/3.7%, and fresh 1024/1418 bytes by 4.6%/4.0%. Image grew by 40 bytes and failed JCC alignment. |
| Direct multiplication in the eight-power setup | 334 → 313 (−6.3%) | 532 → 505 (−5.1%) | Cached 512 bytes slowed by 6.2%. Image grew by 34 bytes and failed JCC alignment. |
| One backward branch in the setup loop | 335 → 332 (−0.9%) | 529 → 533 (+0.8%) | The short-record differences were within run variation. JCC passed, and the image grew by 2 bytes. |

All three trials passed the independent AES-GCM correctness checks for fresh sealing,
opening, and cached sealing at lengths around 192 bytes. They also passed a short record
followed by a larger cached record under the same key.

The retained change splits short one-off calls from the explicit setup for cached sealing
and shares nonce and tag setup between the two. The short path depends only on public record
length. Three alternating comparisons on the same pinned Ryzen logical CPU used 5, 5, and
15 samples per side. Across all 25 samples per side, the median for fresh 64-byte records fell
from 334 to 277 TSC cycles (−17.1%), and for fresh 180-byte records from 531 to 479 (−9.8%).
The other pooled fresh and cached medians changed by −0.6% to +0.7%. The table shows the
change in medians per round and across all samples, plus the median of paired changes.

| Benchmark | Round 1 | Round 2 | Round 3 | Pooled | Paired |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fresh 64 bytes | −18.0% | −18.3% | −16.1% | −17.1% | −16.9% |
| Cached 64 bytes | −1.3% | +1.3% | −0.6% | −0.6% | −0.6% |
| Fresh 180 bytes | −9.4% | −10.2% | −9.8% | −9.8% | −10.0% |
| Cached 180 bytes | −0.3% | −0.6% | +0.3% | +0.3% | +0.3% |
| Fresh 512 bytes | −1.5% | −0.1% | +1.0% | +0.3% | +0.0% |
| Cached 512 bytes | 0.0% | +0.7% | 0.0% | 0.0% | −0.2% |
| Fresh 1024 bytes | +0.3% | +5.8% | −0.7% | 0.0% | +0.6% |
| Cached 1024 bytes | −1.5% | +2.3% | +2.0% | +0.7% | +0.6% |
| Fresh 1418 bytes | +1.2% | +1.0% | +1.0% | +0.5% | +0.8% |
| Cached 1418 bytes | +0.6% | −3.1% | +0.7% | +0.6% | +1.0% |
| X25519 plus ECDSA | −0.6% | −3.4% | +0.7% | −0.3% | +0.1% |

These timings cover one WSL host. The `test/bench.c` X25519-plus-ECDSA proxy measures those
two operations in alternation. The default image shrank by 54 bytes to 17,629 bytes.
Independent AES-GCM tests, Wycheproof vectors, Valgrind constant-time checks, and default,
IPv4, and IPv6 JCC alignment checks passed.

## 5. Measure TCP recovery on high-latency lossy paths

**Status: 128 KiB post-loss flight cap merged in PR #39. A 256 KiB trial regressed lossy and reordering cases and was not retained.**

At 20 Mbit/s, a 2,000-packet queue, and 100 ms round-trip time, a 6 MiB download took
5.94 seconds without loss and 34.06/33.88 seconds with deterministic 1% loss (`BSEED=7`)
in ARM64 Kali WSL/QEMU TCG. Both cases verified the downloaded SHA-256. The loss run's
packet capture showed retransmissions and many duplicate ACKs. Its first TShark summary
classified three retransmissions as RTOs, but the capture did not establish that k18's
timer fired. Emulation and capture overhead affect the timing; this is not a target-CPU
measurement or proof of a TCP defect.

Two GitHub Actions CI runs on the current 64 KiB cap measured a median of 36.08 s with
1% loss at 100 ms RTT and 5.91 s without loss. Two runs with a 128 KiB cap measured
26.44 s with loss and 5.93 s without loss. At 50 ms RTT and 1% loss, the medians were
21.74 s before and 15.06 s after. All downloads passed their SHA-256 checks and the full
CI runs passed. This is a CI network-emulation result, not a target-server CPU benchmark.
Loss is stochastic and CI has no timing threshold. GitHub runners use a
`tc netem` version that rejects the optional `seed` argument, so CI uses stochastic loss;
the seeded case remains a local repeatability tool where supported. `tools/bneck.sh`
reports client-side out-of-order and DSACK counters separately from actual bottleneck qdisc
drops. Linux client counters do not observe retransmissions from the k18 custom TCP sender;
use packet captures (CAP with tools/tl.py) for those. Compare CI timings across runs;
trace which loss-recovery path accounts for the timeouts before changing retransmission,
congestion-control, or pacing behavior. Keep full-file hash verification in every case.

A one-run 256 KiB trial took 35.71 s at 100 ms RTT/1% loss and 16.14 s with queue-60
reordering, versus 25.80 s and 8.82 s for the 128 KiB CI baseline. Its no-loss 100 ms
control was unchanged at 5.89 s versus 5.94 s. The candidate's 1% loss queue-200 case
also took 25.56 s versus 21.04 s. Given these regressions, the 256 KiB cap was discarded;
the timing comparison is directional because CI loss is stochastic.

A follow-up capture at the server TAP and client reproduced a 36.35 s lossy transfer with
41 bottleneck drops; a captured no-loss control took 6.11 s with no drops. Both downloads
verified their hashes. In the lossy trace, TShark marked three data retransmissions as RTOs,
but each followed an ACK with SACK information by less than 1 ms. Those events are consistent
with ACK/SACK recovery, so the tool's RTO labels do not confirm timer-triggered retransmission.
The source has a selective retransmit path that waits for at least three later segments to
be SACKed, plus an RTO path with a 250 ms floor; after loss it halves the congestion window
and now caps outstanding data at 128 KiB. The tested cap reduced completion times on the
two lossy CI cases without changing the no-loss control materially. The available runs do
not establish target-server performance; retain the old limit if target-host results
contradict this CI result.

## 6. Current-main measurements on Ryzen 7 7800X3D under WSL2

**Status: baseline captured; increasing the initial response window from 10 to 14 segments was not retained.**

`make bench` on 2026-11-29 measured 134,905 cycles for X25519 (MAD 2,310), 53,776 for
ECDSA signing (MAD 570), and 196,250 for the two in turn as a handshake (MAD 3,599).
Four raw random qwords took 220 cycles. A fresh 1,418-byte AES-GCM record took 1,448
cycles (MAD 41); a cached record took 1,355 (MAD 85). This is a WSL2 benchmark on a
Ryzen 7 7800X3D, not a bare-metal result for the Skylake target server.

The current `tools/bnecktest.sh` image passed its 6 MiB hash-checked controls twice at
20 Mbit/s, queue 60, 50 ms RTT (3.745 and 3.691 s), and twice at 5 Mbit/s, queue 30,
100 ms RTT (14.932 and 14.778 s). A separate deterministic 1% loss run at 20 Mbit/s,
queue 200, 50 ms RTT completed in 16.657 s and verified the file hash; the bottleneck
reported 41 drops.

An experimental `WIN=14` image was compared with default `WIN=10` for one 6 MiB flow at
20 Mbit/s, queue 10, 50 ms RTT. The three times were 34.201/34.708/34.996 s at `WIN=10`
and 35.253/33.891/34.427 s at `WIN=14`; queue drops were 119/122/125 and 131/122/124,
respectively. The median difference is within the spread of these runs, while the
candidate dropped slightly more packets. At queue 60, the candidate's single run was
3.755 s versus 3.691/3.745 s for the default. This did not show a repeatable gain, so
the default initial window remains 10 segments.

The configured Hetzner benchmark CLI is unavailable in this environment. The WSL2
results are useful for same-host experiments only; validating on the physical target
and its live network remains open.

## 7. Reduce P-256 table-scan loop overhead

**Status: four-way selector unroll is a candidate for CI constant-time verification.**

On the same Ryzen 7 7800X3D WSL2 host, pinned to one CPU, seven baseline runs and five
candidate runs measured 53,098 to 52,464 cycles for signing (−1.2%), 52,097 to 51,117
for nonce stock generation (−1.9%), and 188,578 to 185,713 for the handshake proxy
(−1.5%). Internal `make bench` MAD was 150–600 cycles for signing/stock and 700–4,300
cycles for the handshake proxy. The candidate keeps the full 16-entry masked table scan
at fixed addresses and unrolls four entries per loop iteration. The default image grows
128 bytes (17,629 to 17,757); default, IPv4, and IPv6 image builds pass their JCC checks.

`make test`, `make outside`, and the focused `test/test_select.py` pass. WSL2's Valgrind
cannot start its constant-time run because its loader/debug-symbol combination is
incompatible; the CI workflow installs `libc6-dbg` and must pass `make ct` before merge.
An X25519 multiply-add fusion was also measured and discarded: X25519 regressed 0.54%,
and the 0.51% handshake-proxy improvement was inside paired-run noise.

The GitHub native A/B workflow repeated the comparison on an Intel Xeon 6975P-C, pinned
to one CPU, with five runs per revision. The signing median moved from 39,823 to 39,637
cycles (−0.5%), nonce stock generation from 38,835 to 38,645 (−0.5%), and the handshake
proxy from 134,606 to 134,577 (−0.0%); X25519 changed by +0.1%. This confirms a small,
repeatable improvement in the P-256 operations, but does not show an end-to-end handshake
gain on this runner. The runner is newer than the target Skylake host.
