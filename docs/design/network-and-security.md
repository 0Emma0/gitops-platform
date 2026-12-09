# Network and security design

- **Status:** Living document. Updated with every change to the network or its controls.
- **Scope:** Azure lab environment (`eastus2`): region, IP address plan, traffic flows and ports, connectivity, security controls by layer, and accepted exceptions.
- **Related:** [ADR-0005](../adr/0005-aks-cluster-design.md) (AKS cluster design) · [Architecture diagram](../diagrams/aks-lab.png) · Benchmark: [AKS baseline architecture](https://learn.microsoft.com/azure/architecture/reference-architectures/containers/aks/baseline-aks)

This document records **what** was decided, **why**, and **what would change in production**. Each control has a status: **Built** (applied and verified), **Code** (in Terraform, not yet applied), **Designed** (decided in an ADR, not yet in code), or **Planned**.

## 1. Design principles

1. **Nothing is reachable from the Internet unless a requirement says so.** No public IPs on workloads, no public API server, no inbound NSG rules from the Internet. Every exception is in the register in section 8.
2. **Identity is the perimeter.** Access is granted to Entra ID identities through Azure RBAC; network position alone grants nothing. No shared keys, no local accounts, no stored credentials.
3. **Explicit egress.** Subnets have no implicit Internet access; outbound traffic leaves through one known path with one known IP.
4. **Address space is planned once.** Ranges are chosen to never overlap with future peers (hub, other clouds, other environments), because readdressing a live network is one of the most expensive changes in a platform.
5. **Least privilege at every scope.** Roles are assigned at the smallest scope that works (subnet, vault, registry), never at the subscription.

## 2. Region selection

**Decision:** East US 2 (`eastus2`), single region.

| Criterion | Why it matters | East US 2 |
|---|---|---|
| Availability zones | Zone spreading of nodes is part of the design | Three zones |
| Service coverage | Every service in the plan must exist in-region: AKS with Azure Linux and Cilium, managed Prometheus and Grafana, Key Vault, Container Registry, Azure Load Testing | All available |
| VM family and quota | Node pools need a family with quota on a new subscription | DSv3/DSv4 quota available (DSv5: 0) |
| Cost | Fixed USD 50/month budget | Among the lowest-priced US regions for compute |
| Paired region | Defines the cross-region recovery target if DR is ever designed | Central US |
| Data residency | Determines legal constraints on location | No real data: sample data only |

**Options considered**

| Region | Why not |
|---|---|
| Brazil South | Lowest latency from the operator's location, but higher prices, and latency does not matter for a lab driven through Azure Resource Manager |
| East US | Equivalent; East US 2 was chosen to keep naming, quota and pricing checks on one region |
| West Europe | No residency driver; higher cost |

**Production difference:** region choice is driven by data residency, user latency and the DR pairing, and production runs in two regions (active-passive or active-active) with traffic management in front. A single region is a lab decision, not a recommendation.

## 3. IP address plan

### 3.1 Allocation scheme

Each environment or cloud gets its own `/16`. Ranges avoid the defaults that cause collisions when networks are connected: `10.0.0.0/16` (Azure portal default), `192.168.0.0/16` (home routers, VPN clients) and `172.17.0.0/16`–`172.18.0.0/16` (Docker and kind on the workstation).

| Range | Use | Status |
|---|---|---|
| `10.40.0.0/16` | Hub VNet (shared firewall, gateway, DNS) if hub-spoke is adopted | Reserved, design only |
| `10.50.0.0/16` | Lab environment VNet (this document) | Built |
| `10.51.0.0/16` | A second Azure environment (e.g. staging) | Reserved |
| `10.60.0.0/16` | Second cloud provider (AWS, roadmap Priority 2): reserved so a future site-to-site VPN needs no readdressing | Reserved |
| `10.244.0.0/16` | AKS pod CIDR (overlay) | Designed |
| `10.245.0.0/16` | AKS service CIDR | Designed |

### 3.2 Lab VNet `10.50.0.0/16`

| Subnet | Range | Usable IPs¹ | Purpose | NSG | Egress | Status |
|---|---|---|---|---|---|---|
| (reserved) | `10.50.0.0/24` | — | Platform subnets that need fixed names: `AzureBastionSubnet` (min `/26`), `GatewaySubnet` (`/27`) | — | — | Reserved |
| `snet-web` | `10.50.1.0/24` | 251 | Windows/IIS VMs (hybrid track) | Yes, no inbound rules | None | Built |
| `snet-data` | `10.50.2.0/24` | 251 | SQL Server / data tier | Yes, `1433` from `snet-web` only | None | Built² |
| `snet-pe` | `10.50.3.0/24` | 251 | Private endpoints (Key Vault, registry, SQL) | Policies enabled | — | Planned |
| (reserved) | `10.50.4.0/22` | — | Growth: management, additional tiers | — | — | Reserved |
| `snet-aks` | `10.50.8.0/22` | 1,019 | AKS nodes and internal load balancers | None (AKS manages NIC-level NSG) | NAT Gateway | Built |
| (reserved) | `10.50.12.0/22` | — | Second node subnet: blue/green cluster upgrades | — | — | Reserved |
| (free) | `10.50.16.0/20` and above | — | Unallocated | — | — | — |

¹ Azure reserves five addresses in every subnet. ² The explicit deny rule described in 5.1 is in code; it is applied with the next rebuild.

### 3.3 Sizing rationale

- **`snet-aks` is a `/22` although the lab runs at most five nodes.** With Azure CNI Overlay, pods take addresses from the overlay CIDR; only nodes and internal load balancer frontends consume VNet addresses. A `/22` covers production-scale node counts, upgrade surge and extra node pools. Resizing a subnet that has nodes in it is disruptive, while private address space costs nothing. The real constraint is non-overlap, and that is handled by the allocation scheme.
- **Pod CIDR `10.244.0.0/16`.** Overlay assigns a `/24` per node, so a `/16` supports up to 256 nodes with up to 250 pods each. Pod addresses are not routable outside the cluster: traffic leaving the cluster is translated to the node IP.
- **Service CIDR `10.245.0.0/16`, DNS service `10.245.0.10`.** The DNS IP must be inside the service CIDR and must not be the first address, which is taken by the `kubernetes` service. Neither range may overlap the VNet, peered networks or on-premises ranges.
- **The kind local cluster also uses `10.244.0.0/16` for pods.** This is harmless: the two never share a routing domain.

## 4. Connectivity

| Path | Design | Why | Status |
|---|---|---|---|
| Inbound from the Internet | None. Applications will be published through one entry point: Gateway API on Application Gateway for Containers with WAF, TLS on `443` only | One controlled, inspected entry point instead of public IPs per service | Planned |
| Administration | `az aks command invoke` through Azure Resource Manager; no VPN, no jump host, no public API server | Access is authenticated and authorized by Entra ID and Azure RBAC and recorded in the Activity Log; there is no network path to defend | Planned |
| Egress | NAT Gateway on `snet-aks`, one static public IP; `default_outbound_access_enabled = false` on every subnet | Predictable source IP for third-party allow-lists; SNAT capacity; no hidden Internet access from subnets that should not have it | Built |
| PaaS access | Public endpoints with Entra ID auth today; private endpoints with Private DNS zones in `snet-pe` next | See exceptions E1–E3 | Planned |
| Hybrid / multi-cloud | Not built. Hub-spoke and a site-to-site VPN to the reserved second-cloud range (3.1) are future design documents | The address plan already avoids overlap, so connecting later needs no readdressing | Not in scope |

## 5. Traffic flows and ports

### 5.1 Network security groups

Azure NSGs end with three default inbound rules: `AllowVnetInBound` (65000), `AllowAzureLoadBalancerInBound` (65001) and `DenyAllInBound` (65500). **`AllowVnetInBound` admits every port from anywhere in the VNet**, so an allow rule alone does not restrict east-west traffic. Isolation therefore needs an explicit deny above the default.

| NSG | Priority | Rule | Effect |
|---|---|---|---|
| `nsg-…-web` | — | No custom rules | Internet inbound denied by default; VNet traffic allowed |
| `nsg-…-data` | 100 | Allow TCP `1433` from `10.50.1.0/24` | SQL from the web tier only |
| `nsg-…-data` | 4000 | Deny all from `VirtualNetwork` | Blocks every other east-west flow into the data tier, including other subnets added later |
| `snet-aks` | — | No subnet NSG | AKS manages an NSG on the node NICs; a subnet NSG with only default rules would block LoadBalancer services. Pod-to-pod policy is enforced by Cilium network policies |

A future SQL high-availability setup (Always On) needs intra-subnet traffic on additional ports: those rules are added with that workload.

### 5.2 Flow matrix

| # | Source | Destination | Protocol / port | Purpose | Control | Status |
|---|---|---|---|---|---|---|
| F1 | Engineer workstation | Azure Resource Manager | TCP 443 | Terraform, Azure CLI | Entra ID token, Azure RBAC | Built |
| F2 | Engineer workstation | Terraform state storage (blob) | TCP 443 | Remote state | Entra ID only (Blob Data Contributor), shared keys disabled | Built (E1) |
| F3 | Engineer, Azure Resource Manager | AKS API server (private) | TCP 443 | `az aks command invoke` | Entra ID + Azure RBAC, local accounts disabled | Planned |
| F4 | AKS nodes | API server private endpoint | TCP 443 | Kubelet, control plane traffic | Private, inside the VNet | Planned |
| F5 | AKS nodes | AKS required outbound FQDNs (Microsoft Container Registry, Entra ID, Resource Manager, package repositories) | TCP 443, UDP 123 (NTP) | Node bootstrap, updates, add-ons | Through NAT Gateway; in production through Azure Firewall with the [AKS outbound rules](https://learn.microsoft.com/azure/aks/outbound-rules-control-egress) | Planned |
| F6 | AKS nodes | Azure Container Registry | TCP 443 | Image pull | Kubelet identity with `AcrPull`, no registry credentials | Planned |
| F7 | Pods | Azure Key Vault | TCP 443 | Secrets | Workload Identity (federated token), Key Vault RBAC | Planned |
| F8 | Argo CD | GitHub | TCP 443 | Desired state (pull) | Outbound only, through NAT Gateway; read-only deploy access | Planned |
| F9 | AKS (diagnostics) | Log Analytics | TCP 443 | Control-plane and audit logs | Entra ID auth; workspace local auth disabled | Planned |
| F10 | GitHub Actions | Entra ID, then Container Registry | TCP 443 | Build and push images | OIDC federated credential restricted to repository and branch; no stored secret | Planned |
| F11 | `snet-web` | `snet-data` | TCP 1433 | Application to SQL | NSG allow + explicit VNet deny | Code |
| F12 | Internet | Application entry point | TCP 443 | Public applications | WAF, TLS; nothing else is exposed | Planned |

## 6. Security controls by layer

| Layer | Control | Status |
|---|---|---|
| Identity | Entra ID sign-in; cluster access by group membership with Azure RBAC; AKS local accounts disabled | Planned (AKS) |
| Identity | User-assigned managed identities for the control plane and kubelet, created in the permanent foundation so their role assignments survive rebuilds | Built |
| Identity | Workload Identity for pods; GitHub Actions through OIDC; no client secrets anywhere | Planned |
| Identity | Owner tag is a team, not a person; break-glass and PIM in production (ADR-0005) | Built (tags) |
| Network | No public inbound; private API server; explicit egress; NSG east-west deny on the data tier | Built / Code |
| Network | Cilium network policies, default deny per namespace | Planned |
| Data | State and backup storage: shared keys disabled, OAuth by default, no anonymous access, versioning and soft delete, TLS 1.2 minimum | Built |
| Data | Backup storage: infrastructure (double) encryption, SFTP local users disabled, no cross-tenant replication | Built |
| Data | Key Vault: Azure RBAC authorization, purge protection, soft delete | Built |
| Data | Node disks: encryption at host (feature registered) | Planned |
| Workload | Pod Security Standards, Kyverno policies, image signing verification | Planned |
| Supply chain | Image scanning, signing (cosign), SBOM in CI | Planned |
| Logging | Activity Log for every management operation; AKS audit logs to Log Analytics with a daily cap | Built / Planned |
| Resilience | `CanNotDelete` locks on the state and foundation resource groups; separate Terraform states by lifecycle | Built |

## 7. Production differences

| Area | Lab | Production |
|---|---|---|
| Topology | Single VNet | Hub-spoke: shared firewall, DNS and connectivity in the hub; one spoke per environment or application |
| Egress | NAT Gateway, unfiltered | Azure Firewall (FQDN allow-list, logging) with user-defined routes; NAT Gateway behind it for SNAT scale |
| PaaS endpoints | Public with Entra ID auth | Private endpoints only; public network access disabled |
| Ingress | Planned single entry point | WAF in prevention mode, DDoS Network Protection on public IPs |
| Regions | One | Two, with tested failover |
| Egress resilience | Zonal NAT Gateway (one zone) | Zone-resilient egress design |

## 8. Exception register

Each exception is a deliberate deviation from the principles in section 1. It has a reason and an exit condition. Where a scanner flags an exception (Trivy AZU-0013 for E2, AZU-0012 for E3), the suppression lives in [`.trivyignore.yaml`](../../.trivyignore.yaml): scoped to one file and expiring on 2027-03-31, after which CI fails again until the exception is closed or re-justified.

| ID | Exception | Reason | Compensating controls | Exit |
|---|---|---|---|---|
| E1 | Terraform state storage reachable over its public endpoint | Created before any private network exists; the workstation is outside Azure | Entra ID only, shared keys disabled, versioning, delete lock | Private endpoint plus self-hosted CI runners |
| E2 | Key Vault public network access enabled | No private endpoint subnet yet | Azure RBAC only, purge protection, no secrets stored yet | Private-endpoints phase |
| E3 | Backup storage public network access enabled | Same as E2 | Entra ID only, no keys, no anonymous access | Private-endpoints phase |
| E4 | NAT Gateway in a single zone | A NAT Gateway is a zonal resource; zone-resilient egress needs one NAT Gateway per zone with zonal node pools, not justified for a lab | Egress loss affects outbound only; the cluster is rebuilt from code | Production design (section 7) |
| E5 | AKS Free tier, one system node | Budget and 10 vCPU quota | Not used for anything that needs availability | Standard tier and three system nodes in production |
