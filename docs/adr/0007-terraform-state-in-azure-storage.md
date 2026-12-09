# ADR-0007: Terraform state in Azure Storage, not HCP Terraform

- **Status:** Accepted
- **Date:** 2026-12-09
- **Related:** [ADR-0006](0006-permanent-foundation-and-state-split.md) · [Network and security design](../design/network-and-security.md) (exception E1)

## Context

In other environments I usually keep Terraform state in **HCP Terraform**: it provides state storage with locking, remote runs, policy sets, drift detection and a private module registry as one managed service.

This platform is **Azure-native**, built on Azure services and Entra ID identities end to end, with a **private AKS cluster** where every access path goes through those identities. The state backend has to fit that model.

## Decision drivers

1. One identity plane: state access through Entra ID and Azure RBAC, like every other resource.
2. State stays inside the Azure tenant.
3. CI must be able to reach private resources (private cluster, later private endpoints).
4. No additional vendor, account or cost for a lab within a fixed budget.

## Considered options

| Option | Assessment |
|---|---|
| **HCP Terraform** | Strongest out-of-the-box features (remote runs, policy sets, drift detection, workspace governance). The state leaves the Azure tenant and access is governed by a second identity system. Hosted runners run on the Internet: reaching the private cluster requires self-hosted HCP Terraform agents inside the VNet. Free-tier limits and pricing have changed several times. |
| **Azure Storage backend with Entra ID auth (chosen)** | Native locking (blob leases), versioning and soft delete, shared keys disabled, access through Azure RBAC (`Storage Blob Data Contributor`). The same identity model as the rest of the platform. |
| Local state | No locking, no history, no collaboration. Not acceptable beyond a first experiment. |

## Decision

State lives in a dedicated storage account (`rg-plat-tfstate-*`, created by `scripts/bootstrap-tfstate.sh`): Entra ID authentication only, shared keys disabled, blob versioning and soft delete, `CanNotDelete` lock. One state file per root module (`lab.tfstate`, `foundation.tfstate`).

The capabilities HCP Terraform would add come from the rest of the toolchain:

| HCP Terraform capability | Equivalent here |
|---|---|
| Remote runs | GitHub Actions with OIDC to Entra ID (no stored secret); self-hosted runners inside the cluster to reach private resources |
| Policy sets | Conftest/OPA on the plan JSON in CI |
| Drift detection | Scheduled `terraform plan` in CI |
| Private registry | Modules versioned in Git |

## Consequences

**Positive**
- One identity plane and one audit trail (Azure Activity Log and storage logs) for infrastructure and its state.
- No state outside the tenant; private networking can be applied to the backend itself.

**Negative**
- Remote runs, policy checks and drift detection must be built and maintained in CI instead of being bought as a service.
- The storage account is reachable over its public endpoint until CI runs inside the network (exception E1, with Entra ID only and shared keys disabled as compensating controls).

## Revisit triggers

- A multi-team organisation with many workspaces, where centralised workspace governance outweighs the integration work.
- A requirement for policy-as-code with managed enforcement and audit across teams.
