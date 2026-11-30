# k18 next performance pass Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Find and retain only measurable k18 performance gains, validate current TCP changes, and bring performance documentation up to date.

**Architecture:** Establish reproducible baselines first. Use native cycle benchmarks for crypto and the existing image/network harness for transfers. Test any candidate independently; retain it only after correctness, security, and workload controls pass.

**Tech Stack:** NASM x86-64, Make, Python test/load tools, QEMU, WSL2, GitHub Actions and (if configured) the k18-dev Hetzner benchmark environment.

**Spec:** `docs/superpowers/specs/2026-11-29-performance-next-design.md`

## Global Constraints

- Preserve TLS 1.3 AES-128-GCM, secret-independent crypto behavior, and the existing image/CPU compatibility contract.
- Do not keep changes without repeatable measurements on the affected workload.
- For TCP changes, include no-loss, loss, reordering, and full-file hash verification.
- Use only the configured `k18-dev` context for any billed benchmark server and delete it after measurements.
- Do not implement 0-RTT or session tickets in the transport/crypto tuning patch.

## Review Focus

- A larger post-loss flight cap must not increase loss or recovery time under shallow queues and reordering.
- SACK recovery must not retransmit segments the client already acknowledged.
- Benchmark timing must not be presented without its CPU, path, sample count, and run conditions.
- Any crypto optimization must pass crypto vectors and the project's constant-time check.
- Session resumption must preserve PSK-DHE forward secrecy and reject early data if it is later approved as a separate project.

### Task 1: Reconcile current TCP performance documentation

**Files:** `README.md`, `bench/README.md`, `docs/internals.md`, `docs/pitfalls.md`, `src/tcp.asm` comments.

- [x] Identify and update statements that say SACK is absent or post-loss flight remains at 64 KiB.
- [x] Cross-check the edited descriptions against `src/tcp.asm` and the existing measured results.
- [x] Review the diff for any stale numbers or overstated conclusions.

### Task 2: Capture current baseline and hardware availability

**Files:** `TODO-performance.md` and benchmark result artifact/location, if a run is available.

- [x] Record local CPU model and `make bench` medians for handshake primitives and record sealing.
- [x] Check availability of the configured k18-dev target and load generator without exposing credentials; `hcloud` is unavailable in this environment.
- [x] Run current 6 MiB transfer controls under WSL2 and record image commit, RTT, queue, loss, sample count, and SHA-256 verification.
- [x] Record that physical Hetzner cx23 validation remains open; WSL2 results are directional.

### Task 3: Test a single-flow TCP window experiment

**Files:** `src/tcp.asm` only if a candidate is accepted; `test/` or `tools/` only for a focused regression; `TODO-performance.md`.

- [x] Measure 6 MiB single-flow transfers on shallow and large queues, including no-loss and deterministic 1% loss; file hashes were verified.
- [x] Record completion time, client TCP counters, bottleneck drops, and file-hash result for each recorded run.
- [x] Test `WIN=14` against default `WIN=10` on the shallow and large queues; the results were within run noise, with slightly more drops at the shallow queue, so reject the candidate.
- [ ] Evaluate an adaptive post-loss cap using observed SACK recovery progress; do not use a fixed 256 KiB cap.
- [ ] If no candidate improves the single-flow case without degrading controls, keep the sender unchanged and document the result.
- [ ] If one candidate wins, write a test that fails on the old behavior, verify RED, implement the minimal change, and run required TCP, loss, reordering, and SMP checks.

### Task 4: Compare crypto across available CPU families

**Files:** `TODO-performance.md`; assembly/test files only if a candidate is accepted.

- [x] Run same-revision native benchmarks on the available Ryzen 7 7800X3D WSL2 CPU and record exact model and medians/MAD.
- [x] Run the native A/B workflow on an Intel Xeon 6975P-C runner; the selector improves P-256 signing/stock by about 0.5%, while the full handshake proxy is unchanged.
- [ ] Run same-revision native benchmarks on the primary Hetzner Skylake target; the local hcloud CLI is unavailable.
- [x] Compare RDRAND/CTR_DRBG, X25519, ECDSA, handshake primitives, and fresh/cached GCM.
- [x] Evaluate the X25519 A24 multiply-add fusion; reject it because X25519 regressed 0.54% and the handshake result was within paired-run noise.
- [x] Evaluate the P-256 table-scan loop-unroll candidate; signing, nonce stock generation, and the handshake proxy improved by 1.2%, 1.9%, and 1.5% on pinned WSL2 runs. The change preserves fixed masked reads.
- [x] Run `make test`, `make outside`, focused selector coverage, and default/IPv4/IPv6 image/JCC checks.
- [ ] Pass `make ct` on a compatible runner; local WSL Valgrind fails before entering the test.

### Task 5: Decide separately on TLS resumption

**Files:** `docs/superpowers/specs/2026-11-29-performance-next-design.md` and `TODO-performance.md`.

- [x] Estimate the upper-bound gain from the measured signing cost and assess the current reconnect benchmark and project constraints.
- [x] Record a go/no-go recommendation and required protocol design/tests; session tickets remain a separate protocol feature because the repository explicitly excludes them and no workload evidence justifies changing that boundary.

### Task 6: Final review and integration

- [ ] Run the exact subsystem checks for every retained code change, including CI `make ct`.
- [ ] Compare final benchmark results with the captured baseline and report any unavailable target-host validation.
- [ ] Request an independent review, then submit focused PRs for each retained change.
