# Load Balancing Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task.

**Goal:** Improve ingress distribution across processors where virtio multiqueue is supported and provide a safe HAProxy setup for balancing multiple k18 servers.

**Architecture:** Preserve the existing keyed flow hash and per-processor software rings. Add optional virtio receive queue pairs/control configuration with fallback to queue 0. Add a host-side Python generator for HAProxy configuration that terminates public TLS and balances HTTP requests across private k18 backends.

**Tech Stack:** NASM x86-64 assembly, Python 3 standard library, HAProxy configuration.

**Spec:** `docs/superpowers/specs/2026-11-29-load-balancing-design.md`

## Global Constraints

- Preserve 1-, 2-, and 4-processor operation and existing single-queue virtio compatibility.
- Do not alter the PRF inputs/outputs or connection ownership rules.
- Do not add guest outbound networking or provider API integrations.
- Backends use private HTTP with `--plain80`; public TLS terminates at the proxy.
- Each backend retains its own packed image and private key.

## Review Focus

- Device lacks MQ/control features: exact current queue behavior remains available.
- Device reports fewer queue pairs than CPUs: only supported pairs are enabled; no invalid queue index is touched.
- A nonzero or timed-out `VQ_PAIRS_SET` response: reset the device and fully reinitialize legacy RX0/TX0 with 1,024 RX descriptors. If reset itself does not complete, fail closed because active queue state is unknown.
- Packets arrive on a receive queue different from their keyed owner: handoff still routes them to the original owner.
- HAProxy config values contain injection characters, malformed IPv4/IPv6/DNS endpoints, invalid paths, or weights outside the allowed range: generator rejects them.
- Backend unavailable or unhealthy: generated health checks remove it from service; if all are down, HAProxy reports no available backend.
- Backend does not serve the health path with HTTP 200: operator can configure a known static path or observe a clear config/usage error.

---

### Task 1: Optional virtio receive multiqueue

**Files:**
- Modify: `src/setup.asm`
- Modify: `src/poll.asm`
- Modify: `src/os.asm`
- Modify: `docs/internals.md`
- Modify: `docs/commands.md`

**Interfaces:** Keep existing per-processor software rings and flow ownership. Device queues must be polled by assigned processors and frames handed to the existing owner using `prf`.

- [x] Map offered virtio feature bits, queue layout, control queue, and queue-pair limit from the spec to current setup code. Configure `min(4, max_virtqueue_pairs)` rounded down to a power of two when `CTRL_VQ` and `MQ` are both offered; otherwise retain exactly RX queue 0 and TX queue 0.
- [x] Initialize data queues at indexes `0..(2*N-1)` and control queue at index `2*max_virtqueue_pairs`; use `VQ_PAIRS_SET` after DRIVER_OK to activate N pairs. On a nonzero or timed-out command, reset the device and reinitialize a full-capacity single RX0/TX0 pair; if reset does not complete, fail closed.
- [x] Keep RX storage within 2 MiB by giving each RX queue `1024/N` buffers of 2 KiB maximum, further capped by the offered queue size. Reserve nine 64 KiB ring areas; move PML4/PDT and RX/TX/AP memory bases to non-overlapping locations (`VQ` rings 4–4.5625 MiB, page tables 5–6 MiB, RX 6–8 MiB, TX 8–10 MiB, AP page tables at 10 MiB, three AP BSS copies from 11–17 MiB, and `BIGB` at 18 MiB).
- [x] Poll RX queues on processors selected by `(pair_index & NCPUM) == CPUN`; one processor polls all queues. Route every frame through existing keyed-flow dispatch and preserve DHCP handling on processor 0.
- [x] Protect each destination software ring's capacity check, frame copy, and write-index publication with a per-ring producer lock because multiple RX-queue consumers can target one owner. Keep its owner as the sole consumer; never invoke `drain` while holding a ring lock.
- [x] Keep TX on queue 0 and retain TXLOCK; initialize the remaining active TX queues without sending through them.
- [x] Update memory/queue layout comments and operator docs.
- [x] Record supported-device prerequisites and a QEMU multiqueue launch example.

### Task 2: HAProxy configuration generator

**Files:**
- Create: `tools/haproxy.py`
- Modify: `README.md`
- Modify: `docs/server.md`
- Modify: `docs/commands.md`

**Interfaces:** CLI accepts public domain, proxy certificate path, backend address/weight pairs, optional health path and output path; defaults output to stdout. It never connects to hosts or edits proxy state.

- [x] Parse and validate backend endpoints, domain, path, weights, and file paths before rendering.
- [x] Render public HTTP-to-HTTPS redirect and HTTPS TLS termination with round-robin backends.
- [x] Render HTTP health checks, `Host` header, and private backend HTTP port 80 entries with weights.
- [x] Document distinct backend images, `--plain80`, deployment with `k18 deploy`, proxy certificate ownership, and network restrictions.

### Task 3: Whole-change review and evidence

- [x] Review the assembly changes for virtio feature negotiation, safe fallback, processor affinity, and queue-memory bounds.
- [x] Review generated HAProxy rendering and input handling for injection and malformed addresses.
- [x] Document which runtime and hardware checks remain unrun: multiqueue behavior on a capable QEMU/device and HAProxy parser acceptance were not exercised here.
