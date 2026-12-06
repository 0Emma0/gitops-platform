# gitops-platform

A production-style platform lab on **Azure**: AKS and its supporting services provisioned with Terraform, delivered with ArgoCD, and built the way a regulated, high-availability company would build it.

> **Status:** 🚧 In progress — repository restructured for Azure; remote state and network module next.

## Why this exists

To build and operate a platform as it would be done in a regulated environment: everything as code, every decision documented, every incident written up. The lab is created and destroyed per session, so rebuilding from zero is part of the normal workflow.

The project started as a Proxmox + RKE2 homelab. When that host failed, the lab moved to Azure ([ADR-0004](docs/adr/0004-move-homelab-to-azure-aks.md)); the earlier work is in [`archive/proxmox-homelab/`](archive/proxmox-homelab/).

## Target architecture

| Layer | Tooling |
|---|---|
| Provisioning | Terraform (`azurerm` ~> 4.0), reusable modules + one root module per environment |
| Terraform state | Azure Storage backend, Entra ID auth, shared keys disabled, blob versioning + soft delete, delete lock |
| Networking | VNet with per-subnet NSGs (none on the AKS subnet: AKS manages its own); Azure CNI Overlay |
| Kubernetes | AKS: system + user node pools with autoscaler, Entra ID + Azure RBAC, local accounts disabled |
| Identity | Managed identities, OIDC issuer + Workload Identity; no secrets in Git or tfvars |
| Registry | Azure Container Registry with `AcrPull` for the cluster |
| Delivery | ArgoCD (app-of-apps / ApplicationSets) |
| Observability | Container Insights / Azure Managed Prometheus + Grafana, daily cap on Log Analytics |
| AI workloads | Python services (FastAPI), RAG and agents with evaluations and tracing |

## Conventions

- **Naming:** `<type>-plat-<service>-<env>-<region>`, e.g. `rg-plat-core-lab-eus2`, following the Azure Cloud Adoption Framework pattern. `plat` is the workload prefix (platform). Region `eastus2`.
- **Tags on every resource:** `owner`, `team`, `service`, `env`, `lifecycle`, `cost-center`, `data-classification`, `managed-by`, `repo`.
- **Modules:** variables with descriptions and validation, `outputs.tf`, `for_each` over maps.
- **Cost:** every session ends with everything destroyed or stopped; budget alert at USD 50.

## Progress

- [x] Repository restructured for Azure; homelab archived
- [ ] Remote state bootstrap (storage account, Entra ID auth, lock)
- [ ] Network module: VNet, subnets, NSGs
- [ ] AKS module: node pools, Entra ID + Azure RBAC, Workload Identity, ACR
- [ ] Sample apps: probes, requests/limits, PDB, ingress, HPA, rollout/undo
- [ ] Observability: managed Prometheus + Grafana, Container Insights
- [ ] ArgoCD bootstrap
- [ ] AI services on the platform: FastAPI, RAG/agents, evaluations
- [ ] Later: second environment on AWS EKS

## Repository layout

```
infra/azure/modules/       Reusable Terraform modules (network, aks, ...)
infra/azure/envs/lab/      Root module for the lab environment
scripts/                   One-time bootstrap scripts (e.g. Terraform remote state)
gitops/                    ArgoCD applications (platform add-ons and apps)
docs/adr/                  Architecture Decision Records
docs/postmortems/          Blameless postmortems of real incidents
docs/troubleshooting-log.md  One line per lab session
archive/proxmox-homelab/   Previous Proxmox + RKE2 homelab work
```

## Documentation

- [Architecture Decision Records](docs/adr/)
- [Postmortems](docs/postmortems/)
- [Troubleshooting log](docs/troubleshooting-log.md)
