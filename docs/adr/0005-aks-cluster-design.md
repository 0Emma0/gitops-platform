# ADR-0005: AKS cluster design for the lab

- **Status:** Accepted
- **Date:** 2026-12-08
- **Related:** [ADR-0004](0004-move-homelab-to-azure-aks.md); production detail in `docs/architecture/aks-production-readiness.md` (to be written); benchmark: [AKS baseline architecture](https://learn.microsoft.com/azure/architecture/reference-architectures/containers/aks/baseline-aks)

## Context

The lab needs a Kubernetes cluster on Azure built to the standards of a regulated environment (identity first, no static credentials, everything as code) while staying within a USD 50 monthly budget and being created and destroyed every session.

Constraints found on 2026-12-08:

- **vCPU quota in `eastus2`:** 10 regional vCPUs; DSv3, DSv4 and BS families 10 each; **DSv5 and DASv5 0**.
- **Kubernetes versions offered:** 1.34–1.37 in standard support; 1.37 had only two patch releases.
- `Standard_D2s_v4` is available in all zones of `eastus2` with no restrictions. It supports encryption at host; it has no local temp disk, so ephemeral OS disks are not supported.
- The `Microsoft.Compute/EncryptionAtHost` subscription feature is not registered yet.
- Network: the VNet is `10.50.0.0/16`; AKS nodes use `snet-aks` (`10.50.8.0/22`), which has no subnet NSG.

Every decision lists what the lab uses and what production would use, so the gap is explicit and not discovered later.

## Decision

| Area | Lab | Production | Why |
|---|---|---|---|
| Control plane tier | **Free** | Standard (financially backed uptime SLA, control plane that scales with the cluster) | Free has no SLA; acceptable for a cluster that lives a few hours. Standard is billed per cluster-hour and adds nothing that can be practiced in the lab. Production needs the SLA as an input to its own SLOs. |
| Kubernetes version | **1.36** (N-1). Only the minor is pinned in Terraform; AKS picks the latest patch | N-1, minor pinned. Patches rolled out progressively (lower environments first, production after a soak period with green SLOs), inside a maintenance window, as a recorded change | AKS cannot downgrade a cluster: validation happens before production, and the real rollback is shifting traffic to another cluster. Pinning the patch version would make Terraform fight AKS upgrades (drift). Leaves a real 1.36 → 1.37 upgrade to practice. |
| Network plugin and dataplane | **Azure CNI Overlay with Cilium** (dataplane and network policy) | Same | Overlay: pods get IPs from a private range, not from the VNet, so a /22 node subnet is enough. Cilium: network policies at no extra cost; moving an existing cluster to Cilium is a disruptive, one-way operation, so the lab uses what production would use. |
| Pod / service CIDRs | Pods `10.244.0.0/16`, services `10.245.0.0/16`, DNS `10.245.0.10` | Allocated by central IPAM | Must not overlap the VNet or anything it will ever be peered with. `10.0.0.0/16` (the AKS service default) is also the most common default VNet range, so it is avoided. `10.244.0.0/15` is reserved for cluster-internal ranges. |
| Cluster access | **Entra ID + Azure RBAC, local accounts disabled.** Roles are assigned to an Entra group (`grp-plat-aks-admins-lab`), never to a user; a reader role for day-to-day work, the admin role only when needed. MFA through Entra security defaults | Same, plus PIM (just-in-time admin), Conditional Access and a documented break-glass procedure | No static admin kubeconfig exists; every action is tied to an identity with MFA and is auditable. Group-based access makes joiners and leavers a group change, not a role change. Without PIM, the lab gets just-in-time access by construction: role assignments are scoped to the cluster and are destroyed with it every session. Break-glass in production: Entra emergency-access accounts, excluded from Conditional Access, with sign-ins alerted and tested periodically; local accounts can also be re-enabled through ARM by a privileged role, as a recorded emergency change. The lab's break-glass is `terraform destroy` and rebuild. |
| API server exposure | **Private cluster** (no public endpoint). Admin access through `az aks command invoke`; an optional jump VM behind Azure Bastion, off by default (`enable_jumpbox = false`), for interactive sessions | Private cluster. No standing human access: changes arrive through GitOps, and write access is requested just-in-time through PIM. Interactive access through Zero Trust Network Access (Microsoft Entra Private Access, evaluated per connection by Conditional Access) rather than VPNs or long-lived jump hosts | The API server is the most privileged endpoint in the platform: it should not be reachable from the Internet at all, even behind identity. `command invoke` goes through the Azure Resource Manager API, authorized by Azure RBAC, so it needs no network path, costs nothing and fits the vCPU quota. Terraform is unaffected: it talks to ARM, not to the Kubernetes API. In production the run-command permission is itself privileged and limited to the break-glass role. |
| Audit logging | API server audit logs (`kube-audit-admin`) to Log Analytics with a daily cap, added with observability | All control plane logs to Log Analytics and the SIEM, retention per regulatory requirement, alerts on privileged actions | Who did what, when, is the evidence an audit asks for. Detailed in the observability ADR. |
| Cluster identity | **User-assigned managed identity** for the control plane, with Network Contributor on `snet-aks` only; kubelet identity holds `AcrPull` | Same, created by the platform pipeline before the cluster | With a bring-your-own subnet, the identity needs its role before the cluster is created. A user-assigned identity can be granted the role first; a system-assigned one only exists after the cluster does. Least privilege: scoped to the subnet, not the VNet or the resource group. |
| Workload identity | **OIDC issuer + Workload Identity** | Same | Pods get Entra tokens through federation instead of secrets. Required later for Key Vault / External Secrets. |
| Node pools | **System:** 1 × `Standard_D2s_v4`, tainted for critical add-ons only. **User:** `Standard_D2s_v4`, cluster autoscaler 1–3. Upgrade surge: 1 node | System: 3 nodes across zones. User pools sized from load tests and spread across zones; node auto-provisioning (Karpenter) evaluated for cost efficiency | Fits the 10 vCPU quota: 2 (system) + 6 (user max) + 2 (one surge node during an upgrade). The taint keeps application pods off the nodes that run CoreDNS and other add-ons, so a noisy app cannot starve them. |
| Availability zones | **Both pools spread across zones 1–3** (no extra cost). Not highly available: one system node | Zones 1–3 for every pool with at least 3 system nodes, zone-redundant storage | Zones protect against a datacenter failure. Configuring them in the lab costs nothing and exercises zone-aware scheduling; true HA needs the node count the quota does not allow. An Azure Disk is zonal and cannot follow a pod to another zone, so production also needs zone-redundant (ZRS) disks or replicated data. |
| Outbound traffic | **NAT Gateway** on `snet-aks` (`userAssignedNATGateway`), created by the network module, destroyed with the lab | NAT Gateway, or Azure Firewall with user-defined routing when egress must be filtered and logged | Predictable egress IPs (allow-listing by third parties) and no SNAT port exhaustion. With a bring-your-own VNet the NAT Gateway must exist and be attached to the subnet before the cluster. Billed per hour plus data processed: cents per session, to confirm in the pricing calculator before the first apply. |
| Data at rest | **Encryption at host** on every node (temp disk and caches encrypted too), platform-managed keys | Encryption at host with customer-managed keys (disk encryption set in Key Vault), and KMS encryption of Kubernetes secrets in etcd | Managed disks are encrypted at rest by default; encryption at host extends it to the host cache and temp disks, at no extra cost. It can only be set when a pool is created and needs the `EncryptionAtHost` subscription feature (a one-time subscription setting, like the budget). Customer-managed keys add key lifecycle control that regulators may require. |
| Container registry | **ACR Basic, ephemeral** (destroyed with the lab), admin user disabled, `AcrPull` for the kubelet identity. **To be revisited when CI/CD starts:** move it to the permanent foundation | ACR Premium, private endpoint, geo-replication, only signed and scanned images admitted, permanent | Until CI/CD, nothing in the lab needs image history, so a permanent registry (about USD 5 a month) would pay for unused capabilities. From CI/CD on it becomes necessary: rollback redeploys the exact artifact by digest instead of rebuilding it; images are built once and promoted; CI publishes while the cluster is down; cosign signatures and SBOMs must persist for admission policies to verify them. |
| Node OS | **Azure Linux**, automatic node image upgrades, Image Cleaner removing unused and vulnerable images | Same, with node image upgrades through the same progressive rollout as Kubernetes patches | Azure Linux is a minimal, container-optimized OS maintained by Microsoft: fewer packages, smaller attack surface, no extra cost. Node images carry OS security patches independently of the Kubernetes version. Image Cleaner keeps vulnerable images that are no longer used from lingering on nodes. |

## Options considered and rejected

- **Kubernetes 1.37:** newest, but only two patch releases at decision time.
- **Azure CNI Overlay without Cilium:** no network policies, and a dataplane production would not use.
- **Open public API server (Entra ID only):** simplest, but leaves the endpoint reachable from the whole Internet.
- **Public API server restricted to authorized IP ranges:** better, but still an Internet-facing endpoint, and a dynamic home IP breaks access.
- **VPN Gateway to reach a private cluster:** takes 30–45 minutes to create, incompatible with a lab rebuilt every session.
- **Jump VM always on:** convenient, but it is one more server to patch and harden, it concentrates access to the API server, it costs money every session and its vCPUs compete with the node pools for the 10 vCPU quota. Kept only as an ephemeral, off-by-default fallback.
- **Microsoft Entra Private Access (ZTNA) now:** the most modern option for interactive access, but it adds licensing and Entra configuration that the lab does not need yet. Revisit later.
- **Permanent ACR now:** about USD 5 a month for capabilities (image history, signatures, promotion) not used before CI/CD. Deferred, not rejected.
- **GitHub Container Registry:** free for public images, but pulling with the kubelet's Azure identity (`AcrPull`, no secrets) is the pattern this lab practices.
- **DSv5 VM sizes:** quota is 0 in this subscription; a quota increase is possible but not needed.
- **Standard control plane tier:** the production choice, but its SLA and control plane scaling cannot be exercised in a lab.
- **Load Balancer outbound (AKS default):** free, but egress IPs change with the load balancer and SNAT ports are a known production failure mode.
- **System-assigned cluster identity:** cannot be granted its subnet role before the cluster exists.
- **Node auto-provisioning (Karpenter) now:** modern and cost-efficient, but it chooses VM sizes and the quota allows only a few families. The cluster autoscaler is simpler and predictable within quota.

## Out of scope

Decided in their own ADRs: ingress (ingress-nginx is retired upstream and the AKS managed NGINX add-on reaches end of support in November 2026, so the ingress ADR chooses a Gateway API implementation), observability stack and Log Analytics cost cap, permanent foundation stack (Key Vault, Log Analytics, identities, backup storage), GitOps (Argo CD as primary, installed through the AKS Argo CD extension via ARM so the private cluster needs no network path; Flux as a comparison exercise; GA status of the extension to confirm), secrets management (Key Vault / External Secrets), admission policies (Pod Security Standards through Azure Policy or Kyverno), Microsoft Defender for Containers.

## Consequences

- ✅ No static credentials anywhere in the cluster access path.
- ✅ Network policies available from day one, with the same dataplane as production.
- ✅ Fits quota and budget; the whole cluster is destroyed at the end of each session.
- ✅ Every lab shortcut has a documented production equivalent.
- ✅ No Internet-facing control plane. Nothing outside the VNet (workstation, CI runners) can reach the API server, which makes a pull-based GitOps agent (ArgoCD) running inside the cluster the natural delivery model.
- ⚠️ To validate on the first apply: `az aks command invoke` with local accounts disabled and Azure RBAC enabled. If it fails, the jump VM becomes the admin path.
- ⚠️ `command invoke` is slow and not interactive (no `watch`, no `port-forward`). Interactive sessions turn the jump VM on, with the user pool autoscaler capped at 2 to stay within quota (2 system + 4 user + 2 surge + 2 jump VM = 10 vCPUs).
- ⚠️ Bootstrapping in-cluster components (ArgoCD) cannot use the Terraform `helm` / `kubernetes` providers from the workstation; it runs through `command invoke` or from the jump VM.
- ⚠️ Intensive `kubectl` practice for the CKA happens on a local `kind` cluster, not on AKS.
- ⚠️ No uptime SLA and a single system node: the lab spreads nodes across zones but cannot demonstrate HA, only explain it.
- ⚠️ Two one-time subscription settings outside Terraform: the `EncryptionAtHost` feature registration (like the budget and the Network Watcher setting), recorded in the troubleshooting log.
- ⚠️ The NAT Gateway adds a small hourly cost to every session.
- ⚠️ Until CI/CD, images are lost on every destroy and must be rebuilt and pushed by hand.
- ℹ️ Windows/IIS legacy workloads are practiced on a short-lived Windows VM in `snet-web` (no public IP, Bastion Developer or Run Command, credentials in Key Vault), not on a Windows node pool: Azure CNI powered by Cilium does not support Windows nodes. Run it in a session without the cluster, so it does not compete for vCPU quota.
- ⚠️ Cilium agents use part of each 2 vCPU node: capacity left for workloads is checked when the sample apps are deployed.

## Revisit when

- **CI/CD phase starts: move the ACR to the permanent foundation** (planned for January–February 2027).
- AKS ends standard support for 1.36, or the 1.36 → 1.37 upgrade is practiced.
- The vCPU quota changes or the lab needs more capacity than 10 vCPUs.
- A second environment (EKS, or a second AKS) is added, and with it, IP planning across networks.
- `command invoke` proves too slow for daily work, or a hub network with VPN is added to the lab.
- January–February 2027: 30-day trials of Entra ID P2 and Private Access to practice PIM, Conditional Access and ZTNA, then let them lapse.
- Node auto-provisioning, if quota for more VM families is available.
