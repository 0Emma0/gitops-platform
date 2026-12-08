"""Lab architecture (ADR-0005): what exists today and what is planned.

Render:  python docs/diagrams/aks-lab.py   (inside the project .venv)
Output:  docs/diagrams/aks-lab.png, next to this file.

Conventions (CLAUDE.md "Diagrams as code"):
- Solid lines and boxes: built and verified. Dashed: planned.
- No real IDs, IPs or resource names with random suffixes.
"""

from pathlib import Path

from diagrams import Cluster, Diagram, Edge
from diagrams.azure.compute import ContainerRegistries, KubernetesServices, VMScaleSets
from diagrams.azure.identity import Groups, ManagedIdentities
from diagrams.azure.monitor import LogAnalyticsWorkspaces
from diagrams.azure.network import PrivateEndpoint, Subnets, VirtualNetworks
from diagrams.azure.security import KeyVaults
from diagrams.azure.storage import StorageAccounts
from diagrams.generic.network import Router
from diagrams.onprem.client import User
from diagrams.onprem.gitops import ArgoCD
from diagrams.onprem.network import Internet
from diagrams.onprem.vcs import Github

OUT = Path(__file__).with_suffix("")  # docs/diagrams/aks-lab -> aks-lab.png

PLANNED = {"style": "dashed"}                       # cluster style for planned groups
planned = lambda label="": Edge(label=label, style="dashed", color="gray40")
built = lambda label="": Edge(label=label, color="black")

graph_attr = {"fontsize": "20", "pad": "0.4", "splines": "spline", "nodesep": "0.6", "ranksep": "1.0"}

with Diagram(
    "gitops-platform · AKS lab (ADR-0005)",
    filename=str(OUT),
    show=False,
    direction="LR",
    graph_attr=graph_attr,
):
    # --- Outside Azure ------------------------------------------------------
    engineer = User("Engineer\n(WSL2: Terraform, az CLI)")
    github = Github("GitHub\ngitops-platform")
    internet = Internet("Internet")

    with Cluster("Microsoft Entra ID"):
        admins = Groups("grp-plat-aks-admins-lab\n(Azure RBAC, MFA)")

    # --- Azure subscription -------------------------------------------------
    with Cluster("Azure subscription (lab) · budget alert USD 50 · eastus2"):

        with Cluster("rg-plat-tfstate-prd-eus2 · permanent · delete lock"):
            state = StorageAccounts("Terraform state\nEntra ID auth, no shared keys\nversioning + soft delete")

        with Cluster("Foundation · permanent (planned)", graph_attr=PLANNED):
            kv = KeyVaults("Key Vault\npurge protection")
            law = LogAnalyticsWorkspaces("Log Analytics\ndaily cap")
            uami = ManagedIdentities("Managed identities\ncontrol plane, workloads")

        with Cluster("rg-plat-core-lab-eus2 · ephemeral: destroyed every session"):
            acr = ContainerRegistries("ACR Basic\n(ephemeral until CI/CD)\n")
            nat = Router("NAT Gateway\nassociated with snet-aks\nstable egress IP")

            with Cluster("vnet-plat-core-lab-eus2 · 10.50.0.0/16"):
                vnet = VirtualNetworks("VNet + per-subnet NSGs\n(network module)")
                web = Subnets("snet-web\nreserved: Windows/IIS VM")
                data = Subnets("snet-data\nreserved: SQL")

                with Cluster("snet-aks · 10.50.8.0/22 · no subnet NSG"):
                    with Cluster("AKS private cluster · 1.36 · Cilium · Azure Linux", graph_attr=PLANNED):
                        api = PrivateEndpoint("API server\nprivate endpoint")
                        aks = KubernetesServices("Entra ID + Azure RBAC\nlocal accounts off\nWorkload Identity")
                        system = VMScaleSets("system pool\n1 × D2s_v4")
                        user = VMScaleSets("user pool\n1–3 × D2s_v4\nzones 1–3")
                        argocd = ArgoCD("Argo CD\n(AKS extension)")

    # --- Relationships --------------------------------------------------------
    engineer >> built("state (Storage Blob\nData Contributor)") >> state
    engineer >> built("terraform plan / apply / destroy\n(Azure Resource Manager)") >> vnet
    engineer >> planned("az aks command invoke\n(via ARM, no network path)") >> api
    admins >> planned("cluster roles") >> aks

    api - planned() - aks
    aks - planned() - system
    aks - planned() - user
    user >> planned("AcrPull\n(kubelet identity)") >> acr
    user >> planned("Workload Identity") >> kv
    aks >> planned("audit logs") >> law
    uami >> planned("Network Contributor\non snet-aks") >> aks

    argocd >> planned("pull (GitOps)") >> github
    user >> planned("egress") >> nat >> planned() >> internet
    vnet - built() - web
    web >> built("1433 only") >> data
