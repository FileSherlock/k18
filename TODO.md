# TODO

Open items first. The measurements behind the decided ones are in git history
(`TODO-performance.md`).

## Open

- **Confirm licensing and ownership.** `LICENSE` is Apache-2.0 (keep it: its patent
  grant helps). Confirm the owners may license all included code and contributors
  granted the rights; record the ownership and contribution policy.
- **Require review and CI on `main`.** Branch protection or a ruleset: pull requests,
  one approval, passing CI, stale approvals dismissed. Security-sensitive changes need a
  reviewer who knows the subsystem. Add the broader regression suite to CI where practical.
- **Vulnerability handling.** Use private security advisories for confirmed
  vulnerabilities; coordinate fix and disclosure with the reporter (`SECURITY.md`).
- **Collaborative development.** Separate reusable contribution rules in `CLAUDE.md`
  from personal workflow and push authorization. A contributor guide: subsystem
  owners and reviewers, required tests per subsystem.
- **Releases.** Versioned downloads with checksums and build provenance; compatibility,
  release notes, support policy.
- **Measure on the target CPUs.** Deferred from merged work: `rdrand` cost per handshake
  (about 42,000 cycles on Zen 2, PR #22) on Zen 2 and Skylake; SACK recovery (PRs #23,
  #25) and the 128 KiB post-loss cap (PR #39) on the cx23 (results so far are QEMU TCG
  and CI netem only; if the cx23 contradicts the cap, go back to the old limit).
  A software generator needs a reviewed reseed and failure model before it serves
  handshake secrets.
- **Lossy high-latency paths.** At 100 ms and 1% loss a 6 MiB download takes about
  26 s against 6 s without loss. Trace which recovery path takes the time (a packet
  capture with `tools/tl.py`: TShark's RTO labels were SACK repairs, and Linux client
  counters do not see our retransmissions) before changing retransmission, congestion
  control or pacing. Keep the file hash checked in every case.
- **Pacing for shallow queues.** A 10-packet queue at 50 ms takes 34 s for 6 MiB (4.3 s
  with a 60-packet queue). Revisit only with a signal that tells capacity from delay and
  queue, and keep it only if it costs nothing at 1.2 GB/s on the cx23.

## Decided

- `straight()` tracks operand registers across calls; `xdh` starts the ladder at bit 254.
- `dec ecx; jnz` in place of `loop` in `cswap`, `hmac` and `shaout` (microcoded on Skylake).
- Bulk TSO records: a frame's first record builds the key schedule and all eight GHASH
  powers, the others reuse them (`seal_run`).
- Short one-off records build four GHASH powers (fresh 64-byte records 17% faster).
- P-256 table scan unrolled four entries per iteration (PR #52); X25519 multiply-add
  fusion measured and dropped.
- Non-HOT routines placed around HOT ones to cut padding; `vm` stays first.
- Pacing (burst cap, one- and five-tick) tried under QEMU: no gain, not kept.
- Post-loss flight cap 128 KiB (PR #39); 256 KiB was slower on lossy and reordered paths.
- Initial window stays at 10 segments: 14 showed no repeatable gain.
- Port 80 releases a parked pipelined request on the pure ACK that takes all we sent
  (`ooent`).
- IPv6 SYN-ACKs advertise MSS 1,220.
- Key requests put IP addresses in the SAN, not the CN; a failed first forced renewal
  with no old key to restore cleans up.
- `tools/pack.py` judges brotli apart from gzip, kept only when it saves a wire record;
  where it alone is kept, gzip's place in the table is the file as it is.
