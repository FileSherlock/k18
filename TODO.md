# TODO

Ordered by priority. Performance and image size work comes first; protocol and tooling edge cases follow.

## 1. Handshake CPU and bulk-sealing performance

### [x] Reduce `straight()` size and work

Target: about 77 fewer bytes and about 5,000 fewer uops per handshake in `straight()` (`step.inc`).

- `tools/ec.py::straight()` tracks the operand registers across calls, uses register copies for chained operands, and avoids reloading operands preserved by field operations. `src/curves.asm::xdh` starts the clamped-scalar ladder at bit 254.

### [x] Remove `loop` from hot loops on Skylake

Target: eliminate 3,076 microcoded loop iterations per handshake, about 15,000+ cycles or 4% of a roughly 400k-cycle server handshake on Skylake. On Skylake, `loop rel8` uses un-fused microcode at about 6–7 cycles per iteration, compared with about one cycle for fused `dec ecx; jnz`.

- `src/curves.asm::cswap` and `src/sha.asm::hmac`/`shaout` use `dec ecx; jnz` in the relevant hot loops.

### [x] Reuse sealing setup for bulk TSO records

Target: about 15% faster bulk sealing in `sendrun` and `seal`, for roughly 15–20 bytes of code.

`src/send.asm::sendrun` uses `seal` for the first record and `seal_cached` thereafter; `src/aesgcm.asm::seal_cached` reuses `RK` and `HTAB`. The stated performance target is an estimate and was not remeasured in this documentation update.

Evidence: the implementation is present in `tools/ec.py`, `src/curves.asm`, `src/sha.asm`, `src/send.asm`, and `src/aesgcm.asm`. These optimizations predate this TODO update; no new performance measurements are claimed here.

## 2. Image size: nop elimination

Target: remove most of the 78–96 bytes of HOT padding by reordering standalone crypto routines.

- [x] Keep narrow-mask `vm` (`HOT 0x03000000`, offsets 24 and 25 only) first to pin the mod-32 phase of everything after it.
- [x] Interleave non-HOT routines (`sign`, `rand`, `stock`, `binv`, `hmac`, `expand`, `keys`, `sha256`, `ecinit`) around HOT entries while preserving the `shaend` → `shablk` fallthrough; the combined layout removes all but 2 bytes of HOT padding.
- [x] Trim two safe instructions in `src/aesgcm.asm`: materialize the `0xC2...00` mask with `push -62; pop r8; shl r8, 56`, and use `add esi, 16` for the low `SB` address.

Partial result: moving the `sha.asm` include before `aesgcm.asm` saves 8 bytes in the default image. With NASM 3.01, the same certificate and site, the baseline image was 17,739 bytes and this order builds to 17,731 bytes; HOT padding was 58 and 50 bytes respectively. The 50–70 byte target is not met. Moving `seal_cached` across the AES hot routines also failed the JCC alignment check and was reverted.

Additional result: moving `ecinit` after `inv` in `src/curves.asm` saves 32 bytes from the 17,731-byte image (to 17,699 bytes), with HOT padding reduced from 50 to 18 bytes.

Combined layout result: `src/curves.asm`, `src/sha.asm`, and `src/aesgcm.asm` place standalone routine fragments around HOT entries, leaving `shaend` directly before `shablk`. With NASM 3.01 and the same certificate and site, the image is 17,683 bytes: 56 bytes below the 17,739-byte original baseline, and HOT padding is 2 bytes (the pinned `vm` pad). JCC and `make test` pass; `make outside` passes the Wycheproof and ECDSA checks. `make ct` was not verified because Valgrind's headers are unavailable in the environment. `measure.sh` fails on the hostile-client run with `ConnectionError("closed")`; the same failure was reproduced on the unmodified `acca4433` baseline, so no measure result is claimed.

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
