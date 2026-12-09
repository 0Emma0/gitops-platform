# Architecture Decision Records

Significant decisions are recorded here: the context, the options considered, the decision and its consequences. Accepted ADRs are not rewritten when a decision changes: a new ADR supersedes them, so the history of why the platform looks the way it does is preserved.

| ADR | Decision | Status |
|---|---|---|
| [0007](0007-terraform-state-in-azure-storage.md) | Terraform state in Azure Storage with Entra ID auth, not HCP Terraform | Accepted |
| [0006](0006-permanent-foundation-and-state-split.md) | Permanent foundation in its own Terraform state, separate from the ephemeral environment | Accepted |
| [0005](0005-aks-cluster-design.md) | AKS cluster design: private cluster, identity-only access, Cilium, NAT egress, zones, encryption at host | Accepted |
| [0004](0004-move-homelab-to-azure-aks.md) | Move the platform from a Proxmox homelab to Azure AKS | Accepted |
| [0003](0003-terraform-service-account.md) | Dedicated Proxmox service account for Terraform | Superseded by 0004 |
| [0002](0002-utc-on-servers.md) | Servers and pipelines run in UTC | Accepted (amended 2026-12-08) |
| [0001](0001-cloud-image-over-iso.md) | Ubuntu cloud images with cloud-init instead of ISO installs | Superseded by 0004 |

## Planned

Ingress (Gateway API) · GitOps (Argo CD) · Observability and log cost controls · Secrets management · Admission control · Multi-tenancy · Repository split and image promotion.

## Template

```markdown
# ADR-NNNN: Title

- **Status:** Proposed | Accepted | Superseded by ADR-NNNN
- **Date:** YYYY-MM-DD

## Context
What forces the decision: requirements, constraints, facts verified and when.

## Decision drivers
The criteria the options are judged against, in priority order.

## Considered options
Each option and why it was or was not chosen.

## Decision
What was decided, and the production equivalent where this environment differs.

## Consequences
Positive, negative, and risks with their mitigations.

## Validation
How the decision is verified once implemented.

## Revisit triggers
Events that reopen the decision.
```
