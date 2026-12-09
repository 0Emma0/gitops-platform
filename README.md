# gitops-platform

[![ci](https://github.com/0Emma0/gitops-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/0Emma0/gitops-platform/actions/workflows/ci.yml)

A production-style platform on **Azure**: AKS and its supporting services provisioned with Terraform, delivered through GitOps, and designed with the controls a regulated environment expects. Where this environment trades availability or cost against production practice, the trade-off is documented.

> **Status:** in progress. Built and verified: remote state, permanent foundation, network with NAT egress, repository CI. AKS cluster designed ([ADR-0005](docs/adr/0005-aks-cluster-design.md)); implementation is next.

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

This is the target design. In the diagram, solid lines are built and verified and dashed lines and boxes are not yet built; current progress is tracked in the [roadmap](#roadmap). Numbered circles follow the dataflow described under the diagram. Design decisions, with their production equivalents, are in [ADR-0005](docs/adr/0005-aks-cluster-design.md). The diagram is code: [`docs/diagrams/aks-lab.py`](docs/diagrams/aks-lab.py) (fixed layout with the official Azure icons; dependencies in [`docs/diagrams/requirements.txt`](docs/diagrams/requirements.txt)).

| Layer | Design |
|---|---|
| Provisioning | Terraform (`azurerm` ~> 4.0): reusable modules, one root module per lifecycle (permanent foundation, ephemeral environment), unit tests against a mocked provider |
| Terraform state | Azure Storage, Entra ID auth only (shared keys disabled), versioning, soft delete, delete lock. Chosen over HCP Terraform to keep one identity plane and the state inside the tenant ([ADR-0007](docs/adr/0007-terraform-state-in-azure-storage.md)). Public endpoint is a registered exception (E1) |
| Network | VNet with per-subnet NSGs and an explicit east-west deny on the data tier; NAT Gateway egress with a static IP; no default outbound access ([design](docs/design/network-and-security.md)) |
| Foundation | Key Vault (Azure RBAC, purge protection), Log Analytics (daily cap, local auth off), user-assigned identities, keyless backup storage, separate state and delete lock ([ADR-0006](docs/adr/0006-permanent-foundation-and-state-split.md)) |
| CI | GitHub Actions without cloud credentials: fmt, validate, Terraform tests, TFLint, gitleaks (full history), Trivy IaC scan; actions pinned by commit SHA |
| Kubernetes | AKS private cluster, Kubernetes N-1, Azure CNI Overlay with Cilium, Azure Linux across zones, encryption at host, Entra ID + Azure RBAC with local accounts disabled, Workload Identity ([ADR-0005](docs/adr/0005-aks-cluster-design.md)) |
| Registry | Azure Container Registry, `AcrPull` for the kubelet identity (no pull secrets) |
| Delivery | Argo CD through the AKS extension, pull-based GitOps, environment promotion |
| Observability | Managed Prometheus and Grafana, Container Insights, OpenTelemetry, SLOs with burn-rate alerts |
| AI workloads | Python services (FastAPI), RAG and agents with evaluations and tracing |

## Conventions

- **Naming:** `<type>-plat-<service>-<env>-<region>`, e.g. `rg-plat-core-lab-eus2`, following the Azure Cloud Adoption Framework pattern. `plat` is the workload prefix (platform). Region `eastus2`.
- **Tags on every resource:** `owner`, `team`, `service`, `env`, `lifecycle`, `cost-center`, `data-classification`, `managed-by`, `repo`.
- **Modules:** variables with descriptions and validation, `outputs.tf`, `for_each` over maps.
- **Cost:** environments are destroyed or stopped after use; budget alert at USD 50 per month. Only the Terraform state and the foundation stack are permanent (under USD 1 per month idle).

## Rebuilding the environment

```bash
az login
./scripts/bootstrap-tfstate.sh                 # once: state storage (Entra ID auth, versioning, lock)

# Permanent foundation: once
cd infra/azure/envs/foundation
cp backend.hcl.example backend.hcl             # values printed by the bootstrap script
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan -out=foundation.tfplan && terraform apply foundation.tfplan

# Ephemeral environment: every session
cd ../lab
cp backend.hcl.example backend.hcl
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=backend.hcl
terraform plan -out=lab.tfplan && terraform apply lab.tfplan
terraform destroy                              # end of session; the foundation is not affected
```

`backend.hcl`, `terraform.tfvars` and plan files are gitignored. Tests need no credentials: `terraform init -backend=false && terraform test` in any directory with a `tests/` folder.

## How capabilities are verified

Two levels, so the roadmap never overstates what exists:

- **Built** (checked in the roadmap): applied from code, re-planned with no changes (idempotent), destroyed and rebuilt.
- **Proven**: additionally covered by an automated test, an ADR or runbook, and a failure drill recorded in the [operational log](docs/troubleshooting-log.md). Drills are tracked under *Resilience*.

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

- [x] Repository CI on every push: `fmt`, `validate`, Terraform tests against a mocked provider (network behaviour and the foundation security baseline), TFLint with the Azure ruleset, gitleaks over the full history, Trivy IaC scan with scoped, expiring suppressions. No cloud credentials
- [ ] Delivery pipeline: GitHub Actions to Azure through OIDC, plan on pull request, scheduled drift detection, image build, scan and signing with SBOM, progressive delivery, error-budget gating
- [ ] Hybrid workloads: containerized .NET API on Azure SQL through Workload Identity; legacy Windows/IIS on VMs alongside the cluster
- [ ] Compliance: control mapping to PCI DSS requirement areas; policy checks on Terraform plans
- [ ] AI operations: read-only ops agent (MCP), AI pull request review with mandatory human approval and audit trail
- [ ] FinOps: cost reporting by namespace and tag
- [ ] Network design: hub-spoke and site-to-site VPN (design documents)
- [ ] Second environment on AWS EKS

## Repository layout

```
infra/azure/modules/          Reusable Terraform modules, each with tests/
infra/azure/envs/foundation/  Root module: permanent foundation (own state)
infra/azure/envs/lab/         Root module: ephemeral environment
scripts/                      One-time bootstrap (Terraform remote state)
.github/workflows/            CI: checks, tests, security scans (no cloud credentials)
gitops/                       GitOps manifests (planned: Argo CD phase)
docs/adr/                     Architecture Decision Records
docs/design/                  Design documents (network and security)
docs/diagrams/                Architecture diagrams as code
docs/postmortems/             Blameless postmortems
docs/troubleshooting-log.md   Operational log: changes, failures, findings
archive/proxmox-homelab/      Previous Proxmox + RKE2 homelab
```

## Documentation

- [Network and security design](docs/design/network-and-security.md): region, IP plan, flows and ports, controls, exceptions
- [Architecture Decision Records](docs/adr/)
- [Postmortems](docs/postmortems/)
- [Architecture diagram](docs/diagrams/aks-lab.png)
- [Operational log](docs/troubleshooting-log.md)
