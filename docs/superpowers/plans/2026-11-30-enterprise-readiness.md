# Enterprise Readiness Implementation Plan

> **For agentic workers:** Use focused subagents for independent host-side work; keep the assembly image work under primary review.

**Goal:** Improve k18's release trust and operational recovery while keeping the system portion below 18,000 bytes.

**Architecture:** Keep the serving image small and single-purpose. Put release provenance, supply-chain controls, fleet rollout guidance, health checks, and recovery in CI, host tools, and documentation. Do not add runtime metrics, Secure Boot, or general fleet-control code until a measured design proves it fits the byte budget and matches k18's product scope.

**Tech Stack:** NASM x86-64, Make, Python host tools, GitHub Actions, existing QEMU and network regression tooling.

**Spec:** User requests the previously discussed enterprise-readiness improvements and requires k18 to remain under 18 KB. Apply the strict `< 18000` byte ceiling to the system portion of `os.bin`, measured as `os.bin - site.bin`, for DHCP, fixed IPv4, and IPv6 builds. The full image includes variable site data; the disk wrapper is separate.

## Global Constraints

- Every supported system variant, excluding packed site content, must be strictly smaller than 18,000 bytes.
- The current working tree's optional in-guest multiqueue implementation exceeded the budget, so it was removed; retain cross-server HAProxy balancing outside the guest.
- Preserve TLS 1.3, the static-site-only guest, and existing security properties.
- Keep all current user changes and unrelated working-tree edits intact.
- Do not claim Secure Boot, production observability, or service-level support without implementation and evidence.

## Review Focus

- Default/DHCP system size: enforce `< 18000` at build and CI, separate from total image size.
- Fixed IPv4 and IPv6 size variants: enforce the same limit independently.
- Failed/partial deployments: document an actionable staged rollout and rollback procedure.
- Release artifacts: ensure provenance identifies source revision and artifact digest; don't misrepresent unsigned metadata as trusted attestation.
- Operational health: use proxy/backend checks without expanding the guest protocol surface.

### Task 1: Size ceiling

**Files:** `Makefile`, `.github/workflows/ci.yml`, `docs/commands.md`.

- [x] Add a build-time failure when the system portion of `os.bin` is 18,000 bytes or larger.
- [x] Apply the same gate to all image variants in CI and release builds.
- [x] Report observed sizes and trim optional guest functionality if the current branch exceeds the ceiling.

Ruling: The temporary in-guest virtio multiqueue patch was reverted because it pushed the runtime image above the hard budget. HAProxy based multi-backend load balancing stays host-side and does not consume guest bytes.

### Task 2: Release assurance

**Files:** `.github/workflows/ci.yml`, release metadata tooling/docs as needed.

- [x] Produce a tracked-source SPDX inventory and GitHub attestations for the exact source archive.
- [x] Pin external workflow actions and document the limits of the release evidence.

### Task 3: Deployment operations

**Files:** `docs/server.md`, `docs/commands.md` and, only if justified, a host-side rollout helper.

- [x] Document canary/rolling deployment behind HAProxy, health observation, stop criteria, and rollback.
- [x] Ensure the process uses existing independent backend images and does not require guest changes.

### Task 4: Operational support and health

**Files:** `README.md`, `docs/server.md`, `SECURITY.md` only where necessary.

- [x] State supported environment, recovery expectations, vulnerability response, and product limits clearly.
- [x] Prefer HAProxy health checks and host/proxy telemetry over a new guest metrics endpoint.

### Task 5: Verification and review

- [x] Build DHCP, fixed IPv4, and IPv6 variants and verify each system portion is `< 18000` bytes.
- [x] Parse the release workflow YAML and review its permissions, actions, and artifact claims.
- [x] Review the final diff to ensure pre-existing unrelated changes remain untouched.
