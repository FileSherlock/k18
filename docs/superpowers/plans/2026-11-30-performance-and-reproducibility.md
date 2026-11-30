# Performance Measurement and Reproducible CI Plan

## Files

- Modify `src/os.asm` to expose the checksum symbol to host-only tests.
- Create `test/test_csum.c` and wire it into `Makefile`.
- Modify `test/bench.c` to time checksums at packet-relevant sizes.
- Create `.github/apt-packages.env` and consume it from `.github/workflows/ci.yml` and `.github/workflows/release-assurance.yml`.
- Modify `docs/commands.md` with benchmark commands and pin refresh instructions.

## Steps

1. [x] Add and run the focused checksum test before exporting `csum`; verify the link failure is the expected red result.
2. [x] Export `csum` under `HOST`, build the checksum test, and verify odd/even lengths, wraparound, and padded odd tails against a byte-wise reference.
3. [x] Add checksum benchmark rows to `make bench`; compare repeated median cycle counts across packet-sized and large buffers without adding a CI pass/fail threshold.
4. [x] Pin exact Ubuntu 24.04 package versions in one lock file and use it from both workflows; keep action SHAs and size checks intact.
5. [x] Run focused tests, the regular test target, DHCP/fixed-IPv4/IPv6 builds and size gates, and local QEMU network/performance tests. Remote-load comparison still needs the separate nearby server and generator described in `bench/README.md`.
6. [x] Review the diff to confirm no production checksum change, no production-size regression, and no edits to pre-existing unrelated changes.
