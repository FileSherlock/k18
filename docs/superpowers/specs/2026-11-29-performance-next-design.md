# k18 next performance pass

## Intent

Improve measured k18 performance while preserving its small image, TLS 1.3 security properties, supported CPU behavior, and static-site focus. Use measurements from the actual target class before keeping transport changes.

## Goals

- Validate the merged SACK recovery and 128 KiB post-loss flight cap under real hardware and controlled network conditions where that hardware is available.
- Explain the single-connection large-transfer gap with a repeatable benchmark, then retain a TCP change only if it improves transfers without regressing loss, reordering, or integrity.
- Compare handshake and crypto timings on available CPU families and target hardware; retain assembly changes only after same-machine A/B results and the required constant-time and correctness checks.
- Correct benchmark and internals documentation to describe the current SACK and post-loss behavior.
- Evaluate TLS 1.3 PSK-DHE resumption as a separate, workload-driven feature. Do not silently add it to the transport/crypto tuning patch.

## Non-goals

- Claiming universal performance gains from one WSL or CI runner.
- Raising the post-loss flight cap by a fixed amount without loss/reordering data.
- Enabling 0-RTT, weakening forward secrecy, or weakening cryptographic checks.
- Keeping an optimization that does not show a repeatable gain on its intended workload.

## Approaches considered

1. **Tune by code inspection.** Fast to try, but past static flight-cap and pacing trials regressed constrained paths. Rejected for retained changes.
2. **Measure first, then change one bottleneck at a time.** Use the existing native crypto benchmark and bottleneck transfer harness, compare revisions on the same machine, verify transfer hashes, and keep only demonstrated gains. Chosen because k18 has distinct CPU-limited handshakes and path-limited request/transfer workloads.
3. **Add TLS session tickets immediately.** Could skip the ECDSA signature on repeat connections, but adds transcript/binder, ticket lifetime, key management, and post-handshake behavior; the current project rules explicitly exclude tickets and an internal clock. Deferred pending workload evidence and a separate protocol design.

## Constraints and calls

- The implementation is x86-64 NASM and follows `CLAUDE.md` subsystem-specific verification.
- TCP comparisons must include no-loss, loss, and reordering controls and verify the downloaded SHA-256.
- Measurements must identify CPU, RTT, bandwidth, queue, loss conditions, sample count, and image revision.
- The primary target is the project's Hetzner cx23 Skylake; if that target cannot be reached, record WSL2/CI results as directional and leave target validation open.
- Target-host provisioning uses the project's configured `k18-dev` cloud context only; do not leave paid load generators running.
- User asked to proceed with all recommendations. Benchmarking and documentation proceed now; runtime changes remain evidence-gated.

## Success criteria

- Documentation matches the current sender behavior.
- Baselines and comparison results are recorded with hardware and network conditions.
- Any retained code change has a repeatable, workload-specific gain and passes the required subsystem checks; otherwise the experiment is documented and reverted.
- Session resumption has a separate go/no-go recommendation based on its complexity, supported client behavior, and measured expected benefit.
