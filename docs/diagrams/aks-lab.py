"""Lab architecture (ADR-0005), drawn in the Azure Architecture Center style.

Render:  pip install -r docs/diagrams/requirements.txt && python docs/diagrams/aks-lab.py
         (inside the project .venv; matplotlib for layout,
         and the `diagrams` package, which ships the official Azure icons)
Output:  docs/diagrams/aks-lab.png, next to this file.

Why a fixed layout instead of Graphviz auto-layout: a reference diagram must keep
scope (subscription > region > resource group > VNet > subnet > zone) readable and
the zones side by side. Coordinates are explicit, so every change is a reviewable diff.

Conventions (CLAUDE.md "Diagrams as code"):
- Solid = built and verified. Dashed = planned.
- Numbered circles mark the dataflow, described at the bottom of the image and in README.md.
- No real IDs, IPs or resource names with random suffixes.
"""

from pathlib import Path

import diagrams
import matplotlib

matplotlib.use("Agg")
import matplotlib.image as mpimg  # noqa: E402
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import Circle, FancyBboxPatch  # noqa: E402

OUT = Path(__file__).with_suffix(".png")
ICONS = Path(diagrams.__file__).resolve().parent.parent / "resources"

INK = "#1F2D3D"
MUTED = "#5E6E80"
AZURE = "#0078D4"
VNET = "#57A300"
FONT = "Liberation Sans"

W, H, BOTTOM = 20.0, 12.9, -0.45
fig = plt.figure(figsize=(W, H - BOTTOM), dpi=150)
ax = fig.add_axes([0, 0, 1, 1])
ax.set_xlim(0, W)
ax.set_ylim(BOTTOM, H)
ax.axis("off")
plt.rcParams["font.family"] = FONT


# ---- Drawing helpers -------------------------------------------------------------
def scope(x0, y0, x1, y1, label, color=MUTED, fill="none", planned=False, size=10.5, bold=False):
    """A containment box (subscription, region, resource group, VNet, subnet, zone)."""
    ax.add_patch(FancyBboxPatch(
        (x0, y0), x1 - x0, y1 - y0, boxstyle="round,pad=0,rounding_size=0.12",
        linewidth=1.3, edgecolor=color, facecolor=fill,
        linestyle=(0, (4, 3)) if planned else "solid", zorder=1,
    ))
    ax.text(x0 + 0.15, y1 - 0.12, label, ha="left", va="top", fontsize=size,
            color=INK, fontweight="bold" if bold else "normal", zorder=5)


def icon(path, x, y, label, size=0.85, faded=False):
    img = mpimg.imread(ICONS / path)
    ax.imshow(img, extent=(x - size / 2, x + size / 2, y - size / 2, y + size / 2),
              zorder=4, alpha=0.75 if faded else 1.0, interpolation="lanczos")
    ax.text(x, y - size / 2 - 0.1, label, ha="center", va="top", fontsize=9.5,
            color=INK, linespacing=1.25, zorder=5)


def flow(points, planned=False):
    """Orthogonal connector through the given points, arrowhead at the last one."""
    color = MUTED if planned else INK
    style = (0, (5, 3)) if planned else "solid"
    xs, ys = zip(*points)
    ax.plot(xs[:-1] + (xs[-1],), ys[:-1] + (ys[-1],), color=color, linewidth=1.5,
            linestyle=style, zorder=3, solid_capstyle="butt")
    ax.annotate("", xy=points[-1], xytext=points[-2], zorder=3,
                arrowprops=dict(arrowstyle="-|>", color=color, lw=0, mutation_scale=16,
                                shrinkA=0, shrinkB=0))


def step(n, x, y):
    ax.add_patch(Circle((x, y), 0.17, facecolor=AZURE, edgecolor="white", linewidth=1.2, zorder=6))
    ax.text(x, y - 0.005, str(n), ha="center", va="center", fontsize=9.5,
            color="white", fontweight="bold", zorder=7)


# ---- Title -------------------------------------------------------------------------
ax.text(0.35, 12.55, "AKS Platform Lab · Target Architecture", fontsize=19,
        color=INK, fontweight="bold", va="top")
ax.text(0.35, 12.05, "Single Region (East US 2), Three Availability Zones · Private Cluster · "
        "Identity-Based Access, No Static Credentials · GitOps CI/CD · ADR-0005",
        fontsize=11.5, color=MUTED, va="top")

# ---- Operators (left) ------------------------------------------------------------
icon("onprem/client/user.png", 1.4, 6.85, "Platform Engineer\nTerraform · Azure CLI", size=0.8)
scope(0.35, 2.6, 2.45, 5.1, "Microsoft Entra ID", color=AZURE)
icon("azure/identity/groups.png", 1.4, 4.0, "AKS Admins Group\nAzure RBAC Roles")

# ---- Azure scopes ----------------------------------------------------------------
scope(3.0, 1.4, 16.7, 11.35, "Azure Subscription (Lab)", color=AZURE, size=11.5, bold=True)
scope(3.25, 1.6, 16.45, 10.95, "Region: East US 2 · Availability Zones 1, 2, 3",
      color=AZURE, fill="#F3F8FD", size=11, bold=True)

scope(3.5, 8.5, 6.9, 10.6, "rg-plat-tfstate · Permanent · Delete Lock")
icon("azure/storage/storage-accounts.png", 5.2, 9.6, "Terraform State\nStorage Account · Entra ID Auth")

scope(10.9, 8.5, 16.2, 10.6, "Foundation · Permanent (Planned)", planned=True)
icon("azure/security/key-vaults.png", 11.65, 9.75, "Azure\nKey Vault", faded=True)
icon("azure/monitor/log-analytics-workspaces.png", 12.95, 9.75, "Log Analytics\nWorkspace", faded=True)
icon("azure/identity/managed-identities.png", 14.25, 9.75, "Managed\nIdentities", faded=True)
icon("azure/compute/container-registries.png", 15.5, 9.75, "Azure Container\nRegistry", faded=True)

scope(3.5, 1.85, 16.2, 8.1, "rg-plat-core-lab · Ephemeral · Rebuilt from Code Every Session")
scope(3.75, 2.1, 13.75, 7.6, "Virtual Network 10.50.0.0/16", color=VNET)

scope(4.0, 2.35, 6.3, 5.3, "snet-web · snet-data", color=VNET)
icon("azure/network/subnets.png", 5.15, 4.1, "Reserved for VM Workloads\nNSG: No Internet Inbound\nSQL 1433: Web → Data Only")

scope(6.55, 2.35, 13.5, 7.3, "snet-aks 10.50.8.0/22 · AKS (Planned)", color=VNET, planned=True)
icon("azure/network/private-endpoint.png", 7.6, 6.4, "API Server\nPrivate Endpoint", faded=True)
icon("azure/compute/kubernetes-services.png", 10.0, 6.4, "Azure Kubernetes Service\n1.36 · Cilium · Azure Linux", faded=True)
icon("onprem/gitops/argocd.png", 12.4, 6.4, "Argo CD\nAKS Extension", faded=True)

zones = ((6.8, "System Pool\nUser Pool"), (9.025, "User Pool\nAutoscaler"), (11.25, "User Pool\nAutoscaler"))
for i, (x0, label) in enumerate(zones, start=1):
    scope(x0, 2.6, x0 + 2.0, 4.75, f"Zone {i}", color="#8A99A8", fill="white", planned=True, size=9.5)
    icon("azure/compute/vm-scale-sets.png", x0 + 1.0, 3.75, label, size=0.75, faded=True)

icon("azure/networking/nat.png", 14.95, 3.2, "NAT Gateway", faded=True)

# ---- External (right) ------------------------------------------------------------
scope(17.15, 5.35, 19.65, 10.6, "GitHub")
icon("onprem/ci/github-actions.png", 18.4, 9.75, "GitHub Actions\nBuild · Scan · Sign", size=0.8, faded=True)
icon("onprem/vcs/github.png", 18.4, 6.4, "Repository\nDesired State", size=0.8)
icon("onprem/network/internet.png", 18.4, 3.2, "Internet", size=0.8)

# ---- Dataflow ----------------------------------------------------------------------
flow([(1.4, 7.3), (1.4, 9.6), (4.72, 9.6)])                                  # 1 Terraform -> state
step(1, 2.45, 9.6)
flow([(1.85, 7.15), (3.75, 7.15)])                                           # 1 Terraform -> network
step(1, 2.75, 7.15)
flow([(1.4, 5.85), (1.4, 5.1)], planned=True)                                # 2 sign-in
step(2, 1.75, 5.5)
flow([(1.85, 6.4), (7.12, 6.4)], planned=True)                               # 3 command invoke
step(3, 2.75, 6.4)
flow([(8.05, 6.4), (9.52, 6.4)], planned=True)                               # API -> cluster
flow([(12.85, 6.4), (17.95, 6.4)], planned=True)                             # 4 GitOps pull
step(4, 15.2, 6.4)
flow([(13.5, 6.95), (15.5, 6.95), (15.5, 8.8)], planned=True)                  # 5 AcrPull
step(5, 14.2, 6.95)
flow([(9.8, 6.85), (9.8, 9.75), (11.18, 9.75)], planned=True)                # 6 Key Vault
step(6, 9.8, 9.2)
flow([(10.2, 6.85), (10.2, 8.25), (12.95, 8.25), (12.95, 8.8)], planned=True)  # 7 logs
step(7, 11.5, 8.25)
flow([(13.5, 3.2), (14.5, 3.2)], planned=True)                               # 8 egress
step(8, 14.0, 3.2)
flow([(15.4, 3.2), (17.95, 3.2)], planned=True)
flow([(17.95, 9.75), (15.97, 9.75)], planned=True)                           # 9 CI push
step(9, 17.55, 9.75)
flow([(18.4, 8.75), (18.4, 6.85)], planned=True)                             # 10 tag change
step(10, 18.4, 7.85)

# ---- Legend and dataflow text --------------------------------------------------------
ax.plot([0.4, 1.1], [1.0, 1.0], color=INK, lw=1.5)
ax.text(1.25, 1.0, "Built and verified", va="center", fontsize=9.5, color=INK)
ax.plot([0.4, 1.1], [0.62, 0.62], color=MUTED, lw=1.5, linestyle=(0, (5, 3)))
ax.text(1.25, 0.62, "Planned", va="center", fontsize=9.5, color=INK)
ax.add_patch(FancyBboxPatch((0.4, 0.12), 0.7, 0.26, boxstyle="round,pad=0,rounding_size=0.05",
                            linewidth=1.2, edgecolor=MUTED, facecolor="none", linestyle=(0, (4, 3))))
ax.text(1.25, 0.25, "Planned scope", va="center", fontsize=9.5, color=INK)

DATAFLOW = (
    "Terraform builds everything through Azure Resource Manager; state in a locked storage account, Entra ID auth only.",
    "Engineers sign in with Microsoft Entra ID; cluster access via group membership (Azure RBAC), no local accounts.",
    "Operations use az aks command invoke through Azure Resource Manager: the API server has no public endpoint.",
    "Argo CD pulls the desired state from the Git repository (pull model, nothing inbound to the cluster).",
    "Nodes pull images from Azure Container Registry with the kubelet identity (AcrPull, no registry secrets).",
    "Pods read secrets from Azure Key Vault with Workload Identity (federated, no client secrets).",
    "Control-plane and audit logs go to the Log Analytics workspace (daily ingestion cap).",
    "All outbound traffic leaves through the NAT Gateway (one stable egress IP to allow-list).",
    "GitHub Actions signs in with OIDC (no stored secret), then builds, scans, signs and pushes the image.",
    "The pipeline proposes the new image tag as a Git change; once approved, Argo CD deploys it (step 4).",
)
for i, text in enumerate(DATAFLOW):
    col, row = divmod(i, 5)
    x, y = 3.1 + col * 8.45, 1.08 - row * 0.27
    step(i + 1, x, y)
    ax.text(x + 0.28, y, text, va="center", fontsize=9, color=INK)

fig.savefig(OUT, dpi=150, facecolor="white")
