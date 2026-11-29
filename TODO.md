# TODO

Ordered by priority. Performance and image size work comes first; protocol and tooling edge cases follow.

## 1. Handshake CPU and bulk-sealing performance

### Reduce `straight()` size and work

Target: about 77 fewer bytes and about 5,000 fewer uops per handshake in `straight()` (`step.inc`).

- `fadd19`, `fsub19`, `fsqr`, and `fmul1` preserve `edi`, `esi`, and `ebx`.
- `fmul` preserves `edi` and `ebx`, and sets `esi = ebx`.
- `straight()` currently emits a five-byte `mov reg, REGS + 32*r` before each of the 18 `STEP25519` calls. Track `(edi, esi, ebx)` across those calls to omit repeated loads: Z + T followed by Z - T, T3 + T2 followed by T3 - T2, `ebx = T1` surviving from operation 11 through operation 15, and `edi` on operations 5 and 16. Use two-byte `mov reg, reg` for squarings and chained operands. This loop runs 255 times per handshake.
- In `xdh`, start the ladder at bit 254 instead of 255 (RFC 7748 section 5). Clamping and `byte [rbx+31], 0x7F` always zero bit 255. `STEP25519` on `(1:0)` and `(u:1)` returns `(1:0)` and `(4u^2:4u) == (u:1)`, so the extra step is dead and costs about 370 cycles per handshake.

### Remove `loop` from hot loops on Skylake

Target: eliminate 3,076 microcoded loop iterations per handshake, about 15,000+ cycles or 4% of a roughly 400k-cycle server handshake on Skylake. On Skylake, `loop rel8` uses un-fused microcode at about 6–7 cycles per iteration, compared with about one cycle for fused `dec ecx; jnz`.

- `cswap`: four loops of 255 iterations (1,020 per handshake). Since `R_X` is below 4 GiB, replace `add rdi, 16; loop .s` (6 bytes) with `add edi, 16; dec ecx; jnz .s` (7 bytes), costing one byte.
- `hmac`: 128 loops of 14 iterations (1,792 per handshake). XOR `HB` in qwords or XMM registers, or use `dec ecx; jnz`, to remove the bytewise loops.
- `shaout`: eight loops of 33 iterations (264 per handshake). Replace `loop .o` with `dec ecx; jnz .o`, costing two bytes.

### Reuse sealing setup for bulk TSO records

Target: about 15% faster bulk sealing in `sendrun` and `seal`, for roughly 15–20 bytes of code.

`sendrun` seals up to 45 records back-to-back under the same `[rbp+C_KIV]`, and `bdrain -> prf` does not touch `RK` or `HTAB`. Each `seal` call currently runs `aeskey` and recomputes H..H^4 (`aes4` plus three serial `gh1` calls, about 250 cycles of `seal`'s 1,780 cycles). Add a `seal` entry point that reuses `RK` and `HTAB` for records 2–45.

## 2. Image size: nop elimination

Target: remove most of the 78–96 bytes of HOT padding by reordering standalone crypto routines.

- Every routine in `sha.asm`, `curves.asm`, and `aesgcm.asm` has no fallthrough into it except `shaend -> shablk` and `freeze -> put4`.
- Put narrow-mask `vm` (`HOT 0x03000000`, offsets 24 and 25 only) first to pin the mod-32 phase of everything after it within one byte across default, `IP=`, and `IP6=` builds.
- Interleave non-HOT routines (`sign`, `rand`, `stock`, `binv`, `hmac`, `expand`, `keys`, `sha256`, `ecinit`) to bridge directly into each HOT mask with near-zero nops. Target 50–70 bytes saved with no code changes.
- Trim small instructions where safe: in `aesgcm.asm`, change `mov r8, 0xC200000000000000` (10 bytes) to `push -62; pop r8; shl r8, 56` (8 bytes), saving two bytes; change `add rsi, 16` to `add esi, 16` because `SB` is below 4 GiB, saving one byte.

## 3. Protocol and tooling edge cases

### Port 80 pipelined-request delay

- [x] Check `ooent` on the pure-ACK path and release a parked pipelined request promptly.

### IPv6 SYN-ACK MSS

- [x] Advertise MSS 1,220 in IPv6 SYN-ACKs to match the server's segment cap and IPv6 minimum MTU.

### CLI edge cases

- [x] Keep IP addresses in the SAN and out of the Subject CN when creating a key request.
- [x] Allow failed first forced renewal cleanup to continue when there is no old key to restore.

Evidence: `tools/v6test.py` checks the IPv6 SYN-ACK MSS; `tools/k18test.sh` covers the IP-CN and failed-first-renewal cases. Those scripts were inspected but not completed here: Windows Bash could not run the checked-in CRLF script with its expected path handling. The port 80 ACK path was verified in `src/tcp.asm`.

### Brotli selection in `tools/pack.py`

- [x] Evaluate Brotli independently of the gzip threshold and keep it only when it reduces wire records, as implemented in `tools/pack.py`.

Evidence: `test/test_pack.py::BrotliSelectionTests` covers Brotli qualifying when gzip misses and omitting Brotli when it does not save another wire record.

## 0. Governance and project readiness

### P0: Confirm licensing and ownership

- The repository already contains `LICENSE` with Apache-2.0 terms. Confirm the project owners have authority to license all included code and that contributors have granted the needed rights; record the ownership and contribution policy.
- Keep Apache-2.0 unless the owners decide a different distribution model is intended. Its express patent grant is a useful property for this project.

### P0: Require pull-request review and CI

- Active GitHub workflows now exist in `.github/workflows/`, including a build and crypto-test CI workflow. Keep required checks enabled and add the broader regression suite where practical.
- Configure GitHub branch protection or a ruleset for `main`: require pull requests, at least one approval, passing CI, and dismissal of stale approvals after new commits.
- Make review mandatory for security-sensitive changes and require a reviewer familiar with the affected subsystem before merging.

### P0: Improve vulnerability handling

- `SECURITY.md` currently directs researchers to report vulnerabilities through a public issue. Replace that with private reporting instructions and a clear response and coordinated-disclosure policy.
- Enable GitHub private vulnerability reporting for the repository. Use private security advisories for confirmed vulnerabilities and coordinate fixes and disclosure with reporters.

### P1: Make development collaborative

- `CLAUDE.md` contains project-specific technical requirements mixed with developer-specific workflow and push authorization. Separate reusable contribution guidance from personal operational instructions.
- Create a contributor guide that identifies subsystem ownership/reviewers, required tests by subsystem, and review expectations for security-sensitive changes.

### P1: Create trustworthy releases

- Establish versioned downloadable releases with validated checksums and build provenance.
- Document compatibility, release notes, and a support policy so users can assess whether a build is suitable for production.
