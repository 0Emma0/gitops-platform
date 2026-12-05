# ADR-0004: Move the platform lab from a Proxmox homelab to Azure AKS

- **Status:** Accepted
- **Date:** 2026-12-05
- **Supersedes:** [ADR-0001](0001-cloud-image-over-iso.md), [ADR-0003](0003-terraform-service-account.md)

## Context

The single Proxmox host (mini PC) failed. It was a single point of failure for the whole homelab: RKE2 VMs, local Terraform state and tooling. At the same time, the roles this lab prepares for are Platform/SRE positions on Azure and AKS in regulated environments, so the lab should be closer to that stack.

## Options

1. Replace the hardware and rebuild the Proxmox + RKE2 homelab.
2. Move to Azure: AKS and supporting services provisioned with Terraform, created and destroyed per session.
3. Hybrid: Azure now, a homelab again later.

## Decision

Option 2, keeping option 3 open.

- The Proxmox/RKE2 work is archived under [`archive/proxmox-homelab/`](../../archive/proxmox-homelab/) and tagged `v0-proxmox-homelab`.
- ADRs, postmortems and the GitOps layout stay. [ADR-0002](0002-utc-on-servers.md) (UTC on servers) still applies.
- A multi-cloud environment on AWS EKS is **deferred** until the AKS platform is built, validated and practiced.

## Consequences

- ✅ Closer to target roles: AKS, Entra ID, Key Vault, Azure networking, managed identities.
- ✅ Everything reproducible from code; time to rebuild from zero becomes a tracked metric.
- ✅ Remote state in Azure Storage with Entra ID auth replaces local state.
- ⚠️ Running cost: mitigated by destroying or stopping everything at the end of each session and a budget alert (USD 50).
- ⚠️ No control-plane operations (etcd, RKE2 upgrades) as in the homelab: covered by the archived work and CKA study.
