# Operating k18

k18 is a small static-site server image, not a managed hosting platform. The guest has
no shell, user accounts, package manager, update agent, remote management interface, or
metrics endpoint. Operators build and replace the image from a trusted host.

## Supported deployment shape

- The documented target is x86-64 with `rdrand`, AES-NI, PCLMULQDQ, SSE4.1, BMI2, and
  ADX, booted through BIOS, GRUB, or UEFI with Secure Boot disabled, and using a
  virtio-net device. QEMU and selected cloud-host examples are documented in
  [server setup](server.md); they are examples, not a certified hardware compatibility
  list.
- The guest serves one static site. It supports TLS 1.3 and GET/HEAD, with a limited
  request parser and only the documented headers. It does not provide dynamic
  applications, general-purpose shell access, or on-host content updates.
- A content or certificate change means building a new image and deploying it. A raw
  disk deployment reboots the server and may cause downtime. For multiple backends,
  deploy one at a time behind HAProxy as described in [rolling updates and rollback](server.md#rolling-updates-and-rollback).

## Before deployment

1. Build and review the image from the intended source revision. Keep the build output,
   `pack.conf`, certificate directory, and source revision together. Build and
   certificate directories contain private keys; restrict access and keep protected
   backups.
2. Confirm the target host's CPU, boot mode, virtio-net support, disk layout, and network
   addressing match a documented or independently validated configuration.
3. Use a trusted rescue path and SSH key. A first raw-disk deployment uses `--first`
   because there is no prior on-disk identity to prove. On later raw-disk deployments,
   k18 checks the machine identity before writing; do not bypass that check as a routine
   procedure. The `--grub` path relies on SSH host-key verification instead.
4. For HAProxy deployments, terminate public TLS at the proxy, use distinct images and
   keys per backend, and allow backend port 80 only from the proxy's private network.
   Do not expose the backend HTTP listener publicly.
5. Put provider or network-edge filtering in front of public addresses. Set bandwidth
   and connection-churn protections at that layer, and tune any per-client proxy limits
   for expected traffic and shared NATs. The guest has bounded connection tables, but
   it cannot absorb traffic beyond the host's network capacity or expose its own metrics.

## Health and recovery

Use HAProxy's active HTTP checks and host/proxy monitoring for availability. k18 itself
does not expose metrics or an administrative endpoint. The generated HAProxy config
does not drain hosts or reload the proxy; validate configuration and use the host's
service manager during a rolling update.

Keep a known-good image and matching identity files for each backend. If a write fails,
the machine can remain in its rescue system with a partially written disk; retry using
the documented recovery procedure, and use `--first` only after verifying the machine
through a trusted route. A single-server deployment has downtime during its reboot.

## Release evidence

When a GitHub release is published, `.github/workflows/release-assurance.yml` builds
DHCP, fixed IPv4, and IPv6 variants and rejects any system portion that is 18,000 bytes
or larger. It attaches the source archive, `SHA256SUMS`, `source-inventory.spdx.json`,
and `release-build.json`, and creates GitHub attestations for the source archive and
source inventory. The build job has read-only repository access; a separate short-lived
job receives release-write and attestation permissions. The inventory covers tracked
source files and says that it does not cover the full host build environment or
transitive build dependencies. This workflow does not publish deployable server images,
because those contain operator-specific identity material.

## Security reports and support

Report suspected vulnerabilities through [GitHub's private vulnerability reporting
form](https://github.com/k18labs/k18/security/advisories/new), not a public issue or
pull request. Follow the private disclosure guidance in [SECURITY.md](../SECURITY.md).

The repository documents example hardware and deployment procedures, but does not
promise a service-level agreement, certification, or a complete vendor support matrix.
UEFI Secure Boot is unsupported; the documented UEFI path requires it to be disabled.
