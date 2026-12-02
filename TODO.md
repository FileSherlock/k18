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
  #25), the 128 KiB post-loss cap (PR #39), and how a loss is mended since (every
  report read, new segments meanwhile, the window doubling until the first loss) on the
  cx23: results so far are QEMU and netem only. If the cx23 contradicts the cap, go back
  to the old limit: without it 6 MiB took 11 to 22% less where a path holds more than
  128 KiB and little is lost (20 Mbit/s at 100 ms, 100 Mbit/s at 20 and 50 ms), and 3 to
  9% more through a queue of 10 or 60 packets at 20 Mbit/s.
  A software generator needs a reviewed reseed and failure model before it serves
  handshake secrets.
- **Frames at once into short queues.** With TSO a frame is a third of the window, a
  ninth once something was lost, and the card sends it as one burst. Through a queue of
  10 packets (20 Mbit/s, 50 ms) 6 MiB take 4.9 s, and 3.7 s from an image without TSO,
  where a Linux sender takes 4.2 to 4.7 s and a paced one 3.2 s (`tools/bneck.sh` takes
  either image now). What is left is the window's doubling in frames of a third, before
  the first loss, and what netem moves as one packet: its reordered path takes 8 to 9 s
  with TSO, 3.5 s without. Pacing, or frames by the window's size: only if it costs
  nothing at 1.2 GB/s on the cx23. And the ninth is not measured there: if a connection
  that lost something is slower for it at that rate, it goes back to a third (three lines
  in `tcp.pump`), and the queue of 10 to 15 s.

## Decided

- `straight()` tracks operand registers across calls; `xdh` starts the ladder at bit 254.
- `dec ecx; jnz` in place of `loop` in `cswap`, `hmac` and `shaout` (microcoded on Skylake).
- Bulk TSO records: a frame's first record builds the key schedule and all eight GHASH
  powers, the others reuse them (`seal_run`).
- Short one-off records build four GHASH powers (fresh 64-byte records 17% faster).
- P-256 table scan unrolled four entries per iteration (PR #52); X25519 multiply-add
  fusion measured and dropped.
- Non-HOT routines placed around HOT ones to cut padding; `vm` stays first.
- Pacing (burst cap, one- and five-tick) tried under QEMU: no gain, not kept. (Over the
  path that then stood for a queue of 10 packets: `tools/bneck.sh` gave netem's `limit`
  the packets it was delaying too, so 10 passed in 25 ms and the rest were dropped. The
  narrow place has a qdisc of its own now, and the 34 s were the test's.)
- Post-loss flight cap 128 KiB (PR #39); 256 KiB was slower on lossy and reordered paths.
- Initial window stays at 10 segments: 14 showed no repeatable gain.
- How a loss is mended (`tcp.tx`, `tools/sacktest.py`): every ack's SACK report is read,
  so what is lost in many places goes again as the acks come; an ack that moves on does
  not send again what a report already sent; a report of a segment got twice (D-SACK)
  is no loss, and makes the connection slower to take late for lost; new segments go
  while a loss is mended; the window doubles until the first loss. Eleven paths, 6 MiB,
  an image without TSO: within 15% of a Linux sender with CUBIC (`bench/README.md`),
  from up to four times its time.
- Lossy high-latency paths: at 100 ms and 1% loss 6 MiB take 32 to 36 s, and 29 to 34 s
  from a Linux sender with CUBIC or Reno. That is what halving at every loss costs
  there, not a repair that takes too long.
- Lossy load runs give a fetch 200 s (`taprunc.sh`): a Linux client whose SYN was lost
  asks again after 3, 6, 12 and 24 s, and 60 s held five tries.
- Port 80 releases a parked pipelined request on the pure ACK that takes all we sent
  (`ooent`).
- IPv6 SYN-ACKs advertise MSS 1,220.
- Key requests put IP addresses in the SAN, not the CN; a failed first forced renewal
  with no old key to restore cleans up.
- `tools/pack.py` judges brotli apart from gzip, kept only when it saves a wire record;
  where it alone is kept, gzip's place in the table is the file as it is.
