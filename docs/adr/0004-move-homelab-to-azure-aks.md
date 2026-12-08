# ADR-0004: Move the platform from a Proxmox homelab to Azure AKS

- **Status:** Accepted
- **Date:** 2026-12-05
- **Supersedes:** [ADR-0001](0001-cloud-image-over-iso.md), [ADR-0003](0003-terraform-service-account.md)

## Context

The platform ran on a single Proxmox host (RKE2 VMs, local Terraform state, tooling). The host failed, taking everything with it: a single point of failure with no recovery path other than rebuilding by hand.

At the same time, the target operating model for this platform is a regulated enterprise standardized on Azure: Entra ID, managed identities, Azure networking and AKS. A self-hosted hypervisor exercises a different set of problems from the ones that environment has.

## Decision drivers

1. Eliminate the single point of failure, including for the Terraform state.
2. Run on the stack the platform is designed for (Azure, AKS, Entra ID).
3. Rebuild everything from code, with rebuild time as a measurable property.
4. Keep cost bounded and visible.

## Options

| Option | Assessment |
|---|---|
| 1. Replace the hardware and rebuild Proxmox + RKE2 | Restores the previous state, including the single point of failure; keeps the platform on a stack unlike the target environment. |
| 2. Move to Azure: AKS and supporting services by Terraform, created and destroyed on demand | Matches the target stack; remote state with identity-based access; cost controlled by teardown and a budget alert. |
| 3. Hybrid: Azure now, a homelab again later | Option 2 now, without closing the door on self-hosted work. |

## Decision

Option 2, keeping option 3 open.

- The Proxmox/RKE2 work is archived in [`archive/proxmox-homelab/`](../../archive/proxmox-homelab/) and tagged `v0-proxmox-homelab`.
- ADRs, postmortems and the GitOps layout carry over. [ADR-0002](0002-utc-on-servers.md) (UTC) still applies.
- A second environment on AWS EKS is deferred until the AKS platform is built and validated.

## Consequences

- ✅ The platform runs on the target stack: AKS, Entra ID, Key Vault, Azure networking, managed identities.
- ✅ Terraform state moves to Azure Storage with Entra ID authentication, versioning and a delete lock: it survives the loss of any workstation.
- ✅ Every environment is reproducible from code; time to rebuild from zero becomes a measurable property.
- ⚠️ Usage-based cost: mitigated by destroying or stopping environments after use and a budget alert (USD 50 per month).
- ⚠️ A managed control plane hides etcd and control plane upgrades; those operations are covered by the archived RKE2 work.
