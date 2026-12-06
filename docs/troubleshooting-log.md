# Troubleshooting log

One line per session: date, what was built or broken, what was learned. Larger incidents get a [postmortem](postmortems/).

| Date | Session | Notes |
|---|---|---|
| 2026-12-05 | Repo restructure | Proxmox homelab archived (`v0-proxmox-homelab`); lab moves to Azure AKS ([ADR-0004](adr/0004-move-homelab-to-azure-aks.md)). |
| 2026-12-05 | Workstation setup | WSL2 Ubuntu 24.04; az 2.94.0 and terraform 1.17.3 from signed vendor repos. HashiCorp key fingerprint did not match my reference: the key was rotated on 2026-09-10, verified against the official page. GitHub host key verified against api.github.com/meta. SSH auth and SSH commit signing. |
