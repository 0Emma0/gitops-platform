# gitops-platform

A production-style platform on **Azure**: AKS and its supporting services provisioned with Terraform, delivered through GitOps, and designed with the controls a regulated environment expects. Where this environment trades availability or cost against production practice, the trade-off is documented.

> **Status:** 🚧 In progress. Built and verified: remote state, permanent foundation ([ADR-0006](docs/adr/0006-permanent-foundation-and-state-split.md)), network with NAT Gateway egress (apply, idempotency check, destroy). AKS cluster designed ([ADR-0005](docs/adr/0005-aks-cluster-design.md)); implementation next.

This is a personal platform built on my own Azure subscription; it is not a production system. Every decision records the production equivalent where this environment differs.

## Design principles

1. **Identity over secrets.** Entra ID, managed identities and workload identity federation; no static credentials in the access path.
2. **Minimal Internet exposure.** Private API server; no inbound rules from the Internet; application traffic through a single controlled entry point. Deliberate exceptions are documented in an [exception register](docs/design/network-and-security.md#8-exception-register).
3. **Everything as code, rebuildable on demand.** Environments are ephemeral: created from Terraform and destroyed after use. Rebuild time from zero is a target metric.
4. **Decisions are recorded.** Every significant choice is an [ADR](docs/adr/) with options, trade-offs and revisit triggers.
5. **Failures are documented.** Incidents get blameless [postmortems](docs/postmortems/) with owned action items.
6. **Cost is a design constraint.** Budget alert, teardown after use, and quota checked before sizing.

The platform started as a Proxmox + RKE2 homelab. When that single host failed, it moved to Azure ([ADR-0004](docs/adr/0004-move-homelab-to-azure-aks.md)); the earlier work is in [`archive/proxmox-homelab/`](archive/proxmox-homelab/).

## Target architecture

![Lab architecture](docs/diagrams/aks-lab.png)

Solid lines are built and verified; dashed lines and boxes are planned. Numbered circles follow the dataflow described under the diagram. Design decisions, with their production equivalents, are in [ADR-0005](docs/adr/0005-aks-cluster-design.md). The diagram is code: [`docs/diagrams/aks-lab.py`](docs/diagrams/aks-lab.py) (fixed layout with the official Azure icons; dependencies in [`docs/diagrams/requirements.txt`](docs/diagrams/requirements.txt)).

| Layer | Tooling |
|---|---|
| Provisioning | Terraform (`azurerm` ~> 4.0), reusable modules + one root module per environment |
| Terraform state | Azure Storage backend, Entra ID auth only (shared keys disabled), blob versioning + soft delete, delete lock. Public endpoint by design: the workstation has no private path to Azure; production would use a private endpoint reached from CI runners inside the network |
| Networking | VNet with per-subnet NSGs (none on the AKS subnet: AKS manages its own); Azure CNI Overlay with Cilium (network policies); NAT Gateway for egress; ingress through Gateway API |
| Kubernetes | AKS private cluster (no public API endpoint), Kubernetes N-1, Azure Linux nodes across zones, encryption at host, system + user node pools with autoscaler, Entra ID + Azure RBAC, local accounts disabled |
| Identity | Managed identities, OIDC issuer + Workload Identity; no secrets in Git or tfvars |
| Registry | Azure Container Registry with `AcrPull` for the kubelet identity (no pull secrets) |
| Delivery | Argo CD through the AKS extension (app-of-apps / ApplicationSets), pull-based GitOps |
| Observability | Container Insights / Azure Managed Prometheus + Grafana, daily cap on Log Analytics |
| AI workloads | Python services (FastAPI), RAG and agents with evaluations and tracing |

## Conventions

- **Naming:** `<type>-plat-<service>-<env>-<region>`, e.g. `rg-plat-core-lab-eus2`, following the Azure Cloud Adoption Framework pattern. `plat` is the workload prefix (platform). Region `eastus2`.
- **Tags on every resource:** `owner`, `team`, `service`, `env`, `lifecycle`, `cost-center`, `data-classification`, `managed-by`, `repo`.
- **Modules:** variables with descriptions and validation, `outputs.tf`, `for_each` over maps.
- **Cost:** environments are destroyed or stopped after use; budget alert at USD 50 per month. Only the Terraform state and the foundation stack are permanent (under USD 1 per month idle).

## Rebuilding the environment

```bash
az login
./scripts/bootstrap-tfstate.sh             # one-time: state storage with Entra ID auth, versioning, lock
cd infra/azure/envs/foundation              # one-time: permanent foundation, own state, delete lock
# same init / plan / apply steps as below, with key = "foundation.tfstate" in backend.hcl
cd ../lab
cp backend.hcl.example backend.hcl          # values printed by the bootstrap script
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan -out=lab.tfplan && terraform apply lab.tfplan
terraform destroy                           # after use
```

`backend.hcl`, `terraform.tfvars` and plan files are gitignored.

## How capabilities are verified

A capability counts as done only when it has: code in Git, an automated test that passes, a runbook or ADR, and an entry in the [operational log](docs/troubleshooting-log.md) from breaking it on purpose and recovering.

## Roadmap

**Priority 1: AKS platform**, in build order:

- [x] Remote state: Azure Storage, Entra ID auth, shared keys disabled, versioning, delete lock
- [x] Network module: VNet, subnets, per-subnet NSGs, NAT Gateway egress, no default outbound access
- [x] AKS cluster design ([ADR-0005](docs/adr/0005-aks-cluster-design.md)) and architecture diagram as code
- [x] Permanent foundation: Key Vault, Log Analytics, identities, backup storage (separate state, delete lock)
- [ ] AKS module: private cluster, Cilium, NAT egress, Entra ID + Azure RBAC, Workload Identity
- [ ] Private endpoints with Private DNS zones (Key Vault, SQL)
- [ ] Workloads: own Helm chart, Kustomize overlays, probes, requests/limits, PDB, HPA and KEDA, Gateway API with TLS, load testing
- [ ] Observability: managed Prometheus + Grafana, Container Insights, KQL, OpenTelemetry, SLOs with burn-rate alerts
- [ ] GitOps: Argo CD, multi-tenancy, environment promotion
- [ ] Secrets and certificates: External Secrets + Key Vault, cert-manager, zero-downtime secret rotation
- [ ] Cluster security: Pod Security Standards, NetworkPolicies (default deny), Kyverno
- [ ] Cluster lifecycle: minor version upgrade under load with a runbook and measured errors
- [ ] Resilience: backup and restore, rebuild from zero with measured RTO/RPO, failure drills with runbooks

**Priority 2: around the platform**

- [ ] CI/CD: GitHub Actions with OIDC, Terraform checks and drift detection, secret and IaC scanning, image signing, progressive delivery, error-budget gating
- [ ] Hybrid workloads: containerized .NET API on Azure SQL through Workload Identity; legacy Windows/IIS on VMs alongside the cluster
- [ ] Compliance: control mapping to PCI DSS requirement areas; policy checks on Terraform plans
- [ ] AI operations: read-only ops agent (MCP), AI pull request review with mandatory human approval and audit trail
- [ ] FinOps: cost reporting by namespace and tag
- [ ] Network design: hub-spoke and site-to-site VPN (design documents)
- [ ] Second environment on AWS EKS

## Repository layout

```
infra/azure/modules/       Reusable Terraform modules (network, aks, ...)
infra/azure/envs/foundation/  Root module for the permanent foundation (own state)
infra/azure/envs/lab/      Root module for the ephemeral lab environment
scripts/                   One-time bootstrap scripts (e.g. Terraform remote state)
gitops/                    GitOps manifests (platform add-ons and applications)
docs/adr/                  Architecture Decision Records
docs/design/               Design documents (network and security)
docs/diagrams/             Architecture diagrams as code
docs/postmortems/          Blameless postmortems of real incidents
docs/troubleshooting-log.md  Operational log: changes, failures and findings
archive/proxmox-homelab/   Previous Proxmox + RKE2 homelab work
```

## Documentation

- [Network and security design](docs/design/network-and-security.md): region, IP plan, flows and ports, controls, exceptions
- [Architecture Decision Records](docs/adr/)
- [Postmortems](docs/postmortems/)
- [Architecture diagram](docs/diagrams/aks-lab.png)
- [Operational log](docs/troubleshooting-log.md)
