# Archive: Proxmox + RKE2 homelab

The original lab ran on a single Proxmox VE host. That host failed in December 2026 and the lab moved to Azure AKS ([ADR-0004](../../docs/adr/0004-move-homelab-to-azure-aks.md)).

This folder keeps the work that was completed, for reference. The exact repository state before the move is tagged `v0-proxmox-homelab`.

| Path | Content |
|---|---|
| [`bootstrap/proxmox/`](bootstrap/proxmox/) | Host bootstrap runbook and Ubuntu 24.04 cloud-init template script |
| [`docs/network.md`](docs/network.md) | Homelab network and IP plan |

Related decisions and incidents stay in the main docs: [ADR-0001](../../docs/adr/0001-cloud-image-over-iso.md), [ADR-0003](../../docs/adr/0003-terraform-service-account.md), and the [postmortems](../../docs/postmortems/) from 2026-10-12.
