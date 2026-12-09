# ADR-0005: AKS cluster design

- **Status:** Accepted
- **Date:** 2026-12-08
- **Related:** [ADR-0004](0004-move-homelab-to-azure-aks.md) · Benchmark: [AKS baseline architecture](https://learn.microsoft.com/azure/architecture/reference-architectures/containers/aks/baseline-aks) · Diagram: [`docs/diagrams/aks-lab.png`](../diagrams/aks-lab.png) · Network and security: [design document](../design/network-and-security.md)

## Summary

- **Private cluster**: no Internet-facing API server; administration goes through Azure Resource Manager (`az aks command invoke`), authorized by Azure RBAC.
- **Identity only**: Entra ID + Azure RBAC, local accounts disabled, Workload Identity for pods. No static credentials anywhere in the access path.
- **Production-grade defaults from day one**: Azure CNI Overlay with Cilium, NAT Gateway egress, Azure Linux nodes across availability zones, encryption at host.
- **Sized to constraints**: Free tier, `Standard_D2s_v4` nodes, 10 vCPU quota, environment rebuilt from code and destroyed after use.
- **Every shortcut is explicit**: each lab choice lists its production equivalent and the reason for the gap.

## Context

The platform needs a Kubernetes cluster on Azure built to the standards of a regulated environment: identity first, no static credentials, everything as code. The environment is ephemeral: rebuilt from Terraform and destroyed after use, under a USD 50 monthly budget.

Constraints verified on 2026-12-08:

| Constraint | Value | Impact |
|---|---|---|
| vCPU quota, `eastus2` | 10 regional; DSv3/DSv4/BS 10 each; DSv5/DASv5 0. A self-service increase was rejected (new subscription) | Node size and pool limits |
| Kubernetes versions | 1.34–1.37 in standard support; 1.37 had two patch releases | Version choice |
| `Standard_D2s_v4` | Available in zones 1–4; supports encryption at host; no local temp disk (no ephemeral OS disk) | Node SKU and disk options |
| Network | VNet `10.50.0.0/16`; node subnet `snet-aks` `10.50.8.0/22`, no subnet NSG | CIDR plan, egress design |

## Decision drivers

1. **Security**: no Internet-facing control plane, no static credentials, least privilege, auditable access.
2. **Production parity** wherever it costs nothing, so the environment exercises the same failure modes as production.
3. **Cost and quota**: within budget and 10 vCPUs.
4. **Reproducibility**: everything created from code in one apply; no manual steps beyond documented one-time subscription settings.

## Decision

| Area | Decision | Rationale |
|---|---|---|
| Control plane tier | Free | No SLA; acceptable for an ephemeral environment. |
| Kubernetes version | 1.36 (N-1). Terraform pins the minor only; AKS selects the latest patch at creation | Mature patch history with a long support runway. Pinning only the minor keeps the code valid as patches ship; with automatic patch upgrades (production), a pinned patch would make Terraform fight the platform (drift). |
| Network plugin | Azure CNI Overlay, Cilium dataplane and network policy | Pod IPs do not consume VNet space. Cilium enforces network policies at no extra cost; migrating an existing cluster to Cilium is disruptive and one-way. |
| Pod / service CIDRs | Pods `10.244.0.0/16`, services `10.245.0.0/16`, DNS `10.245.0.10` | No overlap with the VNet or likely peers. Avoids `10.0.0.0/16`, the most common default range. |
| API server | Private cluster. Admin access through `az aks command invoke`; optional ephemeral jump VM behind Bastion, off by default | The most privileged endpoint is not reachable from the Internet. `command invoke` goes through Azure Resource Manager: no network path, authorized by Azure RBAC, recorded in the Activity Log. |
| Human access | Entra ID + Azure RBAC; local accounts disabled; roles granted to an Entra group, reader by default, admin when needed | Every action maps to an individual identity. Access changes are group membership changes. Role assignments are scoped to the cluster and removed with it. MFA enforcement for cluster sign-in requires Conditional Access (production). |
| Cluster identity | User-assigned managed identity, Network Contributor on `snet-aks` only; kubelet identity holds `AcrPull` | With a bring-your-own subnet the role must exist before the cluster; a system-assigned identity cannot be granted it in advance. Scoped to the subnet; production narrows it further with a custom role (subnet read and join). |
| Workload identity | OIDC issuer + Workload Identity | Pods obtain Entra tokens by federation; no secrets to store or rotate. |
| Node pools | System: 1 × `Standard_D2s_v4`, `CriticalAddonsOnly` taint. User: `Standard_D2s_v4`, cluster autoscaler 1–3. Max surge 1 | 2 + 6 + 2 (surge) = 10 vCPUs. The taint keeps application load away from CoreDNS and other add-ons. |
| Availability zones | Both pools spread across zones 1–3 | No charge for zone placement; exercises zone-aware scheduling. Not HA with one system node. |
| Egress | NAT Gateway on `snet-aks` (`userAssignedNATGateway`) | Stable egress IP for third-party allow-lists; far larger SNAT port capacity than load balancer outbound rules. Must exist before the cluster. A NAT Gateway is a zonal resource: egress is not zone-resilient. |
| Data at rest | Encryption at host, platform-managed keys | Extends encryption to host caches and temp disks at no cost. Only settable at pool creation; requires the `EncryptionAtHost` subscription feature. |
| Node OS | Azure Linux; automatic node image upgrades; Image Cleaner | Minimal, container-optimized OS with a smaller attack surface. Unused vulnerable images are removed from nodes. |
| Container registry | ACR Basic, admin user disabled, ephemeral | No image history is needed before CI/CD exists. Revisited when CI/CD starts (see *Revisit triggers*). |

## Considered options

| Area | Option | Why not |
|---|---|---|
| API access | Public endpoint, Entra ID only | Reachable from the whole Internet. |
| API access | Public endpoint with authorized IP ranges | Still Internet-facing; IP allow-lists are a weak control for a moving client. |
| API access | VPN Gateway into the VNet | 30–45 minutes to create; incompatible with an environment rebuilt on demand. Network-wide access, not per resource. |
| API access | Always-on jump VM | Another server to patch and harden, concentrates access, and consumes quota. Kept only as an ephemeral fallback. |
| API access | Microsoft Entra Private Access (ZTNA) | The production target for interactive access; adds licensing and Conditional Access configuration not justified yet. |
| Dataplane | Azure CNI Overlay without Cilium | No network policy enforcement. |
| Version | 1.37 (N) | Two patch releases at decision time. |
| Tier | Standard | Its value (SLA, control plane scaling) does not apply to an ephemeral environment. |
| Egress | Load Balancer outbound (default) | Egress IPs tied to the load balancer; SNAT exhaustion is a known failure mode. |
| Identity | System-assigned control plane identity | Cannot be granted its subnet role before the cluster exists. |
| Scaling | Node auto-provisioning (Karpenter) | Chooses VM sizes; quota allows few families. The cluster autoscaler is predictable within quota. |
| Registry | Permanent ACR now; GitHub Container Registry | Permanent ACR deferred to CI/CD. GHCR would lose pull-by-identity (`AcrPull`, no secrets). |
| Size | DSv5 family | Quota is 0. |
| Windows | Windows node pool for legacy workloads | Azure CNI powered by Cilium does not support Windows nodes. Legacy Windows/IIS runs on VMs next to the cluster. |

## Production differences

| Area | This environment | Production |
|---|---|---|
| Tier and HA | Free; 1 system node | Standard (uptime SLA); 3 system nodes across zones; zone-redundant storage |
| Version management | Latest patch at each rebuild | Patches rolled out progressively (lower environments first, soak period, SLO gate) in maintenance windows, as recorded changes. AKS cannot downgrade: rollback is traffic shift to another cluster |
| Human access | Entra group, reader/admin roles | No standing write access: GitOps for changes, PIM for just-in-time admin, Conditional Access, ZTNA for interactive access, tested break-glass accounts |
| Admin path | `command invoke` | Run-command restricted to the break-glass role |
| Egress | Single NAT Gateway (one zone) | Zone-resilient egress design, or Azure Firewall with user-defined routes when egress must be filtered and logged |
| Data at rest | Platform-managed keys | Customer-managed keys (disk encryption set) and KMS encryption of Kubernetes secrets |
| Registry | ACR Basic | ACR Premium, private endpoint, geo-replication, signed and scanned images only |
| Audit | Control plane audit logs to Log Analytics (with observability) | Audit logs to the SIEM with regulatory retention and alerts on privileged actions |

## Consequences

**Positive**
- No Internet-facing control plane and no static credentials in the access path.
- Network policies, zone spreading, NAT egress and encryption at host behave as in production.
- There is no network path to the API server from outside the VNet, which makes a pull-based GitOps agent running inside the cluster the natural delivery model.

**Negative**
- No uptime SLA and no real HA (single system node).
- `command invoke` is slow and non-interactive (no `watch`, no `port-forward`).
- In-cluster bootstrap cannot use the Terraform `helm` / `kubernetes` providers from outside the network; it goes through AKS extensions (ARM) or `command invoke`.
- One-time subscription settings live outside Terraform (`EncryptionAtHost` registration, budget, Network Watcher auto-creation): recorded in the troubleshooting log.

**Risks and mitigations**

| Risk | Mitigation |
|---|---|
| `command invoke` fails with local accounts disabled | Validated on first apply; fallback is the ephemeral jump VM |
| Add-ons (Cilium, gateway, GitOps, monitoring agents) exhaust 2 vCPU nodes | Requests and allocatable capacity measured when workloads are deployed; components enabled per need |
| Regional capacity or quota changes block a rebuild | Quota checked before design changes and before each rebuild; documented fallback SKUs (DSv3, same size) |
| Accidental deletion of Terraform state during teardown | State lives in a separate resource group with a delete lock, blob versioning and soft delete |
| Images lost on every rebuild until CI/CD | Accepted; addressed by the registry revisit trigger |

## Validation

Checked after the first apply; each check becomes an automated test:

- `az aks show` reports a private FQDN and no public FQDN; the API server is unreachable from outside the VNet.
- `az aks get-credentials --admin` fails (local accounts disabled).
- A member of the reader group can list pods but cannot delete them; a non-member is denied.
- `az aks command invoke` runs `kubectl get nodes` successfully.
- Nodes run Azure Linux, are spread across zones and report encryption at host enabled.
- Egress from a pod presents the NAT Gateway public IP.
- A default-deny NetworkPolicy blocks pod-to-pod traffic until an explicit allow is added.
- The kubelet pulls from ACR without image pull secrets.

## Open items

- Confirm `az aks command invoke` behaviour with local accounts disabled and Azure RBAC.
- Confirm the general availability status of the Argo CD extension for AKS before relying on it.
- Confirm NAT Gateway hourly and data-processing cost in the pricing calculator.

## Out of scope

Each gets its own ADR:

- Ingress: Gateway API implementation (ingress-nginx is retired upstream; the AKS managed NGINX add-on reaches end of support in November 2026).
- Permanent foundation: Key Vault, Log Analytics, identities, backup storage ([ADR-0006](0006-permanent-foundation-and-state-split.md)).
- GitOps: Argo CD as primary, installed through the AKS extension; Flux evaluated for comparison.
- Observability stack and Log Analytics cost controls.
- Secrets management (Key Vault with External Secrets or the CSI driver).
- Admission control (Pod Security Standards through Azure Policy or Kyverno) and Defender for Containers.
- Multi-tenancy (namespaces, quotas, RBAC per team).

## Revisit triggers

- **CI/CD is introduced**: move the ACR to the permanent foundation (rollback by digest, build once and promote, persistent signatures and SBOMs).
- AKS ends standard support for 1.36.
- Quota or capacity needs change.
- A second environment is added (cross-network IP planning).
- `command invoke` proves inadequate for operations, or private connectivity (VPN or ZTNA) is introduced.
- Quota for more VM families becomes available (re-evaluate node auto-provisioning).
