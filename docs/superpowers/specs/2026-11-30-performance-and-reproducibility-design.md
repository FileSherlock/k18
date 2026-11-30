# Performance Measurement and Reproducible CI Design

## Intent

Add repeatable evidence for checksum correctness and cost, measure network performance with the existing load tools, retain the strict system-image size gate, and make CI's direct package dependencies explicit and pinned.

## Goals and constraints

- Test the shared assembly checksum routine on odd/even buffers and carry wraparound without changing its carry-sensitive implementation unless measurements justify it.
- Add checksum timings to the existing host assembly benchmark and record how to run the end-to-end network benchmark.
- Keep DHCP, fixed IPv4, and IPv6 system portions strictly below 18,000 bytes.
- Pin GitHub Actions by commit and package dependencies by explicit Ubuntu package versions; document how to refresh pins. Avoid freezing security updates indefinitely.
- Do not alter production behavior or runtime image size for test and benchmark support.

## Approaches

1. **Add test and timing only (chosen):** exercise `csum` directly and benchmark packet-sized and larger inputs. Keep the existing network load generator as the system-level profile. This gives useful evidence with minimal implementation risk.
2. **Rewrite or unroll checksum now:** could improve throughput, but carry propagation and odd-byte handling are fragile, and IPv6 has little size headroom. Not chosen without benchmark evidence.
3. **Freeze the entire CI runner in a container or dated package snapshot:** more complete environment capture, but complicates QEMU/network tests and may hold security fixes back. Pin direct package versions and action SHAs instead, with a deliberate refresh process.

## Implementation choices

- Export `csum` only in the host test build; this must not change production image bytes.
- Add a byte-wise reference test for lengths 1 through a bounded buffer size, plus explicit carry and odd-byte cases.
- Add fixed-input `csum` measurements to `make bench`; do not impose a noisy CI performance threshold.
- Keep the existing three-variant size checks in Make and CI, and assert all three again during verification.
- Store exact apt package versions in a CI lock file consumed by CI and release assurance. Update the lock intentionally as part of runner maintenance.

## Non-goals

- No checksum algorithm rewrite absent a repeatable measured improvement.
- No guest changes, added runtime CPU use, or relaxation of the 18 KB ceiling.
- No claim that local QEMU measurements predict a remote production network.
