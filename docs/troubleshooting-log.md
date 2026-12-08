# Troubleshooting log

One line per session: date, what was built or broken, what was learned. Larger incidents get a [postmortem](postmortems/).

| Date | Session | Notes |
|---|---|---|
| 2026-12-05 | Repo restructure | Proxmox homelab archived (`v0-proxmox-homelab`); lab moves to Azure AKS ([ADR-0004](adr/0004-move-homelab-to-azure-aks.md)). |
| 2026-12-05 | Workstation setup | WSL2 Ubuntu 24.04; az 2.94.0 and terraform 1.17.3 from signed vendor repos. HashiCorp key fingerprint did not match my reference: the key was rotated on 2026-09-10, verified against the official page. GitHub host key verified against api.github.com/meta. SSH auth and SSH commit signing. |
| 2026-12-06 | Azure account + first apply | Account had 3 empty Pay-As-You-Go subscriptions in one tenant; one had an unnamed Owner and an unknown service principal as Contributor. Kept a clean subscription, cancelled the other two (portal: account management, not infrastructure). Budget USD 50 (forecasted 100% + actual 50/80/100%) created via the Consumption REST API after the portal attempt did not persist. Registered `Microsoft.Storage` (new subscription; azurerm 4.x registers the core set itself). State bootstrap ran twice: second run reused everything (idempotent). First `plan -out` / `apply` / `destroy` of the network (9 resources). Azure auto-created `NetworkWatcherRG` outside Terraform: to remove and disable auto-creation. CLI gotchas: `-o table` hides `id`/`type` keys; `az account list` is cached (`--refresh`). |
