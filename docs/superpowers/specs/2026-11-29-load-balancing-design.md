# Load Balancing Design

## Intent

Improve how k18 distributes work both inside a server and across a group of servers, without weakening its per-connection ownership rules or changing its small static-server role.

## Goals

- Let virtio-net spread receive-queue work across processors when the device advertises a supported multiqueue mode.
- Keep the existing keyed flow hash as the authority for connection ownership; unsupported devices retain the current single-queue behavior.
- Provide a provider-neutral HAProxy configuration generator for multiple k18 backends, with public TLS termination, health checks, and weighted request distribution.
- Document how to pack and deploy separate backend images and restrict backend access to the proxy.

## Non-goals and anti-goals

- Do not make k18 a reverse proxy, add outbound network connections to the guest, or change its TLS/HTTP protocol implementation.
- Do not alter the flow hash, SYN-cookie inputs, connection tables, or early-segment ownership to chase speculative processor weights.
- Do not extend `publish` by looping over hosts; its live-certificate ownership check assumes the public hostname reaches the target host.
- Do not manage cloud provider APIs, DNS, proxy certificates, or firewall rules automatically.

## Approaches considered

### In one server

1. **Bias the existing flow hash away from processor 0.** Small code change, but current evidence does not show processor imbalance and the change can overload other processors. Rejected.
2. **Optional virtio receive multiqueue with software handoff to the existing flow owner.** Uses hardware/device queues when available while preserving the keyed flow hash. Recommended; unsupported devices retain current behavior.
3. **Dynamic per-flow least-loaded assignment.** Requires new ownership state and safe packet lookup before dispatch, risks hot-path overhead and per-CPU state races. Rejected for this change.

### Across servers

1. **DNS round robin.** Minimal setup, but no active health checks or quick failure removal. Rejected as the main solution.
2. **Provider-neutral HAProxy front end with TLS termination and private HTTP backends.** Health checks, weighted balancing, and TLS key isolation; requires a separate proxy and operator-managed certificate/firewall. Recommended.
3. **Built-in k18 proxy or provider-specific automation.** Conflicts with k18's intentionally isolated guest and varies by hosting provider. Rejected.

## Design decisions

- Negotiate multiqueue only when the virtio device advertises both `CTRL_VQ` and `MQ` and at least two queue pairs. Configure a power-of-two queue count capped at four and the device maximum; each processor polls the queues whose index masked by `NCPUM` equals its processor number. With one processor it polls every active RX queue. This avoids moving AP startup earlier in boot.
- Keep the total RX buffer pool at 2 MiB by dividing it evenly across active RX queues; cap each queue to its share and the device's queue size. Allocate nine 64 KiB ring areas for four queue pairs and the control queue, move page tables out of that range, and relocate RX/TX/AP memory regions so they do not overlap. Place AP page tables at 10 MiB, AP BSS copies from 11 MiB through 17 MiB, and `BIGB` at 18 MiB; derive the table space from the updated `BIGB` as the current code does. If multiqueue is unavailable, configure exactly the existing RX0/TX0 pair.
- Configure the device control queue at queue index `2 * max_virtqueue_pairs`, as required by VirtIO, even when only up to four data pairs are used. Use the control queue to activate the selected pair count after DRIVER_OK.
- If `VQ_PAIRS_SET` is rejected or times out, reset the device and reinitialize the original single RX/TX pair with all 1,024 RX buffers. If device reset itself times out, fail closed because queue activation state is unknown.
- Keep transmission on TX queue 0 (virtqueue index 1) and retain the existing global transmit lock; the change balances receive/dispatch work.
- Keep AES-based `prf` flow ownership unchanged. Multiple receive-queue consumers can produce to the same destination ring, so protect each ring's capacity check, frame copy, and producer-index publication with a per-ring lock; its owner remains the sole consumer.
- Generate HAProxy configuration in a host-side tool. Terminate public TLS at HAProxy and forward HTTP to backend port 80. Backends must be packed with `--plain80` and reachable only from the proxy network.
- Use active HTTP checks against a configurable backend path, default `/`, and round-robin distribution with optional per-backend weights.
- The proxy owns the public certificate. Pack/deploy each backend independently; do not share a backend image/private key between machines.

## Constraints

- Preserve 1-, 2-, and 4-processor startup and the existing single-queue virtio device compatibility.
- Preserve the existing PRF output uses for table buckets, SYN cookies, and early segments.
- Generated configuration must validate and quote/escape all user-provided values; invalid backend addresses, domains, paths, weights, and certificate paths must fail before output.
- No provider APIs or remote side effects are part of the generator.

## Remaining validation

- The NASM image builds succeeded for DHCP, fixed IPv4, and IPv6 configurations. `tools/haproxy.py` passed Python bytecode compilation.
- Runtime multiqueue behavior still needs a modern virtio device/QEMU backend with multiqueue enabled; no throughput improvement is claimed without that measurement.
- HAProxy parser acceptance and live health-check behavior still need validation on a host with HAProxy installed.
