# Low-Idle-CPU Design

## Intent

Reduce CPU use when k18 has no packets or queued work while preserving its current busy-poll path when work is present. The goal is low idle CPU, not zero CPU while serving traffic.

## Approach

Use the local APIC periodic timer to wake each active processor from `HLT` after about 100 microseconds. Each processor continues its existing packet, housekeeping, and signing checks after the wake. If work is found, the existing poll loop handles it immediately and keeps polling while work remains. If the APIC timer cannot be calibrated, keep the current polling behavior.

This avoids configuring NIC MSI-X and does not change virtio queue ownership. It adds bounded idle-to-first-packet latency and periodic interrupt overhead. On sustained traffic, the target is to retain the existing processing path and throughput.

## Constraints

- The system portion of each image remains strictly below 18,000 bytes.
- Do not enable arbitrary hardware interrupts. Mask legacy PIC interrupts and install only the APIC timer vector.
- The timer handler only acknowledges the local APIC interrupt and returns; it does not parse network data or share mutable request state.
- Make the idle check and `HLT` sequence race-safe so packets or ring work cannot be stranded.
- If timer setup/calibration fails, do not execute `HLT`; retain busy polling.
- Preserve one-, two-, and four-processor behavior, the timer queue, DHCP renewals, and the existing fault-reset policy.
- Keep all hot traffic processing unchanged unless benchmarks require otherwise.

## Non-goals

- Zero CPU while handling requests; active traffic requires CPU work.
- Immediate NIC-triggered wake-up; that requires VirtIO MSI-X or PCI interrupt routing and is a larger change.
- New user-facing configuration or a kernel metrics endpoint.
- Relaxing the 18,000-byte system cap.

## Acceptance

- Build DHCP, fixed IPv4, and IPv6 variants; every system portion remains below 18,000 bytes.
- In QEMU, idle CPU time drops substantially compared with the polling baseline.
- In QEMU and on an available host, packet handling still works, first-packet latency is bounded by the timer interval plus scheduling jitter, and loaded throughput remains within run noise of baseline.
- No timer configuration leaves the CPU halted indefinitely; unsupported or failed timer setup falls back to polling.
