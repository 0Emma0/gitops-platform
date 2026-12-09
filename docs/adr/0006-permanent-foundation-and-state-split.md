# ADR-0006: Permanent foundation and Terraform states split by lifecycle

- **Status:** Accepted
- **Date:** 2026-12-09
- **Related:** [ADR-0005](0005-aks-cluster-design.md) · [Network and security design](../design/network-and-security.md)

## Context

The lab environment is created and destroyed every session to stay within a USD 50 monthly budget. Some resources cannot follow that cycle:

- **Key Vault with purge protection** cannot be purged. A deleted vault keeps its name reserved for the whole retention period, so recreating it every session would fail on the name.
- **Managed identities** carry role assignments (subnet, registry, Key Vault). A new identity on every rebuild means new principal IDs, re-created assignments and Entra ID replication delays on every apply.
- **Logs and backups** exist to outlive what they describe. A workspace or a backup account destroyed with the cluster defeats its purpose.

## Decision drivers

1. A routine `terraform destroy` must be unable to delete long-lived resources, not just unlikely to.
2. Idle cost of whatever stays permanent: under USD 1 per month.
3. Rebuild speed and reliability of the ephemeral environment.
4. Production parity: platform foundations are managed separately from workloads.

## Considered options

| Option | Assessment |
|---|---|
| Everything in one state, foundation protected with `prevent_destroy` | `prevent_destroy` makes a full `destroy` fail instead of skipping those resources, so every session would need targeted destroys. It is a guard rail, not isolation. |
| Everything ephemeral, including Key Vault | Breaks on purge protection (name reserved after deletion) or forces purge protection off, which production would never accept. Identities and their role assignments churn on every rebuild. |
| **Separate root module and state for the foundation (chosen)** | Lifecycle boundaries map to state boundaries: the lab state does not contain the foundation, so its `destroy` cannot reach it. |

## Decision

- **Two root modules, two states** in the same backend: `envs/foundation` (`foundation.tfstate`, permanent) and `envs/lab` (`lab.tfstate`, ephemeral).
- **The foundation contains:** Key Vault (Azure RBAC, purge protection, 7-day retention), Log Analytics (daily cap, local auth disabled), AKS control-plane and kubelet user-assigned identities, and backup storage (no shared keys, infrastructure encryption, versioning).
- **A `CanNotDelete` lock** on the foundation resource group, plus `prevent_destroy` on the resources that hold data (Key Vault, backup storage). Two independent guards: Azure refuses the delete, and Terraform refuses to plan it. Deleting anything there is a deliberate, reviewed change.
- **The lab consumes the foundation** read-only, by resource ID (data sources or remote state outputs). It never manages foundation resources.
- **The container registry joins the foundation** when CI/CD starts ([ADR-0005](0005-aks-cluster-design.md), revisit triggers).

**Production equivalent:** the same split, owned by different teams and pipelines. A platform or landing-zone pipeline manages shared foundations with its own identity and approvals. Workload pipelines get read access to it and cannot modify it.

## Consequences

**Positive**
- Blast radius follows lifecycle: a mistake in the lab code cannot affect keys, logs, identities or backups.
- Each lab rebuild has fewer resources to create and no identity propagation delays.
- Plans are smaller and the two stacks do not contend for one state lock.

**Negative**
- Two stacks to apply in order on a first build (foundation, then lab).
- A cross-stack dependency: renaming a foundation output can break the lab plan. Outputs are treated as an interface.

**Risks and mitigations**

| Risk | Mitigation |
|---|---|
| Foundation drift goes unnoticed because it is rarely applied | A plan of the foundation stack is part of every session start; scheduled drift detection in CI later |
| Accidental deletion | Resource group lock; purge protection on the vault; soft delete and versioning on storage |
| Permanent resources slowly accumulate cost | Daily ingestion cap; budget alert; the foundation is reviewed when the monthly cost report is introduced |

## Validation

- First apply created 8 resources; a second plan returned no changes (idempotent).
- The lock is listed on the resource group (`az lock list`).
- A full apply and destroy of the lab stack (13 resources) left the foundation untouched.
