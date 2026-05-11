# Private AKS + Bastion Bicep Template

This repository contains an Azure Bicep template for deploying:

1. A private AKS cluster in a dedicated virtual network.
2. A separate virtual network for Azure Bastion Standard.
3. Bidirectional VNet peering between Bastion and AKS VNets.
4. A dedicated AKS subnet with explicit internet egress through a NAT Gateway.
5. Managed Istio enabled on the AKS cluster.
6. An optional private Ubuntu jumpbox VM in the Bastion VNet for SSH-based AKS administration.

## Files

- [infra/main.bicep](infra/main.bicep): Main infrastructure template.
- [infra/main.bicepparam](infra/main.bicepparam): Example parameter values for deployment.

## Architecture Summary

The template deploys the following resources in a single resource group:

1. AKS networking and egress resources:
- AKS VNet with two subnets:
- `snet-aks-system` for the AKS system node pool.
- `snet-aks-outbound` for a user node pool.
- NAT Gateway and Public IP associated to `snet-aks-outbound`.
2. Bastion networking resources:
- Bastion VNet with `AzureBastionSubnet`.
- Optional `snet-jumpbox` subnet for a private Linux jumpbox VM.
- Bastion Standard host with a dedicated Standard Public IP.
3. Connectivity:
- Two VNet peering resources, one in each VNet.
4. AKS cluster:
- Private API server enabled.
- System-assigned managed identity.
- One system pool and one user pool.
- Managed Istio enabled via `serviceMeshProfile.mode = Istio`.
5. Optional jumpbox VM:
- Ubuntu 22.04 LTS Gen2 Linux VM.
- No public IP address.
- SSH key authentication only.
- NSG allows inbound SSH from `AzureBastionSubnet` and denies SSH from other VNet sources.

## Prerequisites

1. Azure CLI installed.
2. Bicep CLI support available through Azure CLI.
3. Permissions to create AKS, networking, and Bastion resources in the target subscription/resource group.
4. Registered resource providers (usually auto-registered, but explicit registration is recommended):

```powershell
az provider register --namespace Microsoft.ContainerService
az provider register --namespace Microsoft.Network
```

## Deployment

1. Authenticate and select your subscription:

```powershell
az login
az account set --subscription <subscription-id-or-name>
```

2. Create or use a resource group:

```powershell
az group create --name <resource-group-name> --location eastus
```

3. Review and update parameters in [infra/main.bicepparam](infra/main.bicepparam) if needed.

4. Deploy the template:

```powershell
az deployment group create \
  --resource-group <resource-group-name> \
  --template-file infra/main.bicep \
  --parameters infra/main.bicepparam
```

## What To Customize First

Typical first edits in [infra/main.bicepparam](infra/main.bicepparam):

1. `location`
2. `aksName`
3. `bastionName`
4. CIDR ranges:
- `aksVnetAddressPrefix`
- `aksSystemSubnetPrefix`
- `aksOutboundSubnetPrefix`
- `bastionVnetAddressPrefix`
- `bastionSubnetPrefix`
- `serviceCidr`
- `dnsServiceIp`
5. Compute sizing:
- `nodeVmSize`
- `systemNodeCount`
- `userNodeCount`
6. Optional AKS version pinning:
- `kubernetesVersion` (empty string uses default regional version)
7. Optional jumpbox deployment:
- `deployJumpbox` (set to `true`)
- `jumpboxSshPublicKey` (required when `deployJumpbox = true`)
- `jumpboxVmName`
- `jumpboxSubnetPrefix`
- `jumpboxVmSize`
- `jumpboxAdminUsername`

## Outputs

After a successful deployment, the template returns:

1. `aksId`
2. `bastionId`
3. `aksVnetId`
4. `bastionVnetId`
5. `jumpboxVmId` (empty when `deployJumpbox = false`)
6. `jumpboxPrivateIp` (empty when `deployJumpbox = false`)

## Validation After Deployment

Run these checks:

```powershell
az aks show --resource-group <resource-group-name> --name <aks-name> --query "{privateFqdn:privateFqdn,mesh:serviceMeshProfile.mode}" -o table
az network bastion show --resource-group <resource-group-name> --name <bastion-name> --query "sku.name" -o tsv
az network vnet peering list --resource-group <resource-group-name> --vnet-name <aks-vnet-name> --query "[].{name:name,state:peeringState}" -o table
```

## Accessing The Private AKS Cluster

This deployment supports two operational access patterns.

### Option 1: Direct Bastion To AKS Tunnel (Preview)

Use this option when Preview features are acceptable.

Prerequisites:

1. Bastion SKU is Standard or Premium.
2. Bastion native client support is enabled.
3. Bastion is in the AKS VNet or in a peered reachable VNet (this template provides peering).
4. You have required roles:
- Reader on AKS cluster.
- Reader on Bastion resource.
- Reader on target AKS VNet (if Bastion is in a peered VNet).

Steps:

1. Sign in and select subscription:

```powershell
az login
az account set --subscription <subscription-id-or-name>
```

2. Get AKS credentials:

```powershell
az aks get-credentials --admin --name <aks-name> --resource-group <resource-group-name>
```

3. Open Bastion tunnel to AKS:

```powershell
az aks bastion --name <aks-name> --resource-group <resource-group-name> --admin --bastion <bastion-resource-id>
```

4. Update kubeconfig server endpoint to use localhost tunnel port (as described in the Microsoft Bastion AKS article).

5. Test cluster access:

```powershell
kubectl get nodes
```

Notes:

1. This method is currently Preview.
2. For public AKS with authorized IP ranges, add Bastion public IP to allowed ranges.

### Option 2: Bastion + Jump Host VM (GA-Friendly Fallback)

Use this option when you want a fully established jump-host pattern.

Pattern:

1. Deploy a private VM in Bastion VNet (not in AzureBastionSubnet).
2. Connect to that VM through Bastion.
3. Run Azure CLI and kubectl from the VM to access AKS private API.

Recommended steps:

1. Set `deployJumpbox = true` and provide `jumpboxSshPublicKey` in [infra/main.bicepparam](infra/main.bicepparam).
2. Deploy the template.
3. Connect to the VM through Bastion using SSH.
3. Ensure AKS private DNS name resolves from VM.
4. On VM, run:

```powershell
az login
az account set --subscription <subscription-id-or-name>
az aks get-credentials --admin --name <aks-name> --resource-group <resource-group-name>
kubectl get nodes
```

When to choose this method:

1. You require non-Preview operational paths.
2. You want a durable admin workstation in Azure for cluster operations.

## Post-Deployment Configuration

These steps are required after the Bicep deployment completes. They cannot be automated in the template without additional assumptions about your environment.

### 1. Assign Required RBAC Roles

The deployment does not assign any RBAC roles. Assign these manually to the identity (user, group, or service principal) that will operate the cluster:

| Role | Scope | Required For |
|---|---|---|
| `Azure Kubernetes Service Cluster Admin` or `Cluster User` | AKS cluster | Getting kubeconfig credentials |
| `Reader` | AKS cluster resource | Bastion-to-AKS tunnel (Option 1) |
| `Reader` | Bastion resource | Bastion-to-AKS tunnel (Option 1) |
| `Reader` | AKS VNet | Bastion-to-AKS tunnel from peered VNet (Option 1) |

```powershell
$aksId = az aks show --resource-group <resource-group-name> --name <aks-name> --query id -o tsv
$bastionId = az network bastion show --resource-group <resource-group-name> --name <bastion-name> --query id -o tsv
$aksVnetId = az network vnet show --resource-group <resource-group-name> --name <aks-vnet-name> --query id -o tsv
$principalId = "<your-user-or-group-object-id>"

az role assignment create --assignee $principalId --role "Azure Kubernetes Service Cluster Admin Role" --scope $aksId
az role assignment create --assignee $principalId --role "Reader" --scope $bastionId
az role assignment create --assignee $principalId --role "Reader" --scope $aksVnetId
```

### 2. Link the AKS Private DNS Zone to the Bastion VNet

When AKS is deployed as a private cluster, a private DNS zone is created automatically in the AKS-managed node resource group (named `MC_<rg>_<aks-name>_<location>` by default). This zone is automatically linked to the AKS VNet but **not** to the Bastion VNet.

Without this link, DNS resolution for the AKS private API server endpoint will fail from the Bastion VNet.

Steps:

1. Find the private DNS zone name:

```powershell
$nodeRg = az aks show --resource-group <resource-group-name> --name <aks-name> --query nodeResourceGroup -o tsv
az network private-dns zone list --resource-group $nodeRg --query "[].name" -o tsv
```

2. Add a VNet link for the Bastion VNet:

```powershell
$dnsZone = "<private-dns-zone-name-from-step-above>"
$bastionVnetId = az network vnet show --resource-group <resource-group-name> --name <bastion-vnet-name> --query id -o tsv

az network private-dns link vnet create \
  --resource-group $nodeRg \
  --zone-name $dnsZone \
  --name "link-bastion-vnet" \
  --virtual-network $bastionVnetId \
  --registration-enabled false
```

### 3. Enable Bastion Native Client Support (Required for Option 1)

The direct Bastion-to-AKS tunnel (Option 1) requires native client support and tunneling to be enabled on the Bastion resource.

**Recommended: add `enableTunneling: true` to the Bastion properties in `infra/main.bicep` before deploying**, under the `properties` block of the `bastionHosts` resource:

```bicep
properties: {
  enableTunneling: true
  // ... other properties
}
```

If the Bastion has already been deployed without this property, enable it after deployment:

```powershell
az network bastion update \
  --resource-group <resource-group-name> \
  --name <bastion-name> \
  --enable-tunneling true
```

> **Note:** `enableTunneling` is a Preview feature. It requires Bastion Standard or Premium SKU, which this template deploys.

### 4. Verify Managed Istio Is Active

Confirm the Istio mesh profile was applied correctly:

```powershell
az aks show \
  --resource-group <resource-group-name> \
  --name <aks-name> \
  --query "serviceMeshProfile" -o json
```

Expected output:

```json
{
  "istio": { "components": null, "revisions": null },
  "mode": "Istio"
}
```

Also verify that Istio control plane pods are running:

```powershell
az aks get-credentials --admin --name <aks-name> --resource-group <resource-group-name>
kubectl get pods -n aks-istio-system
```

### 5. Verify AKS Node Pool Health

Confirm both node pools have reached `Ready` state:

```powershell
az aks nodepool list \
  --resource-group <resource-group-name> \
  --cluster-name <aks-name> \
  --query "[].{name:name,state:provisioningState,count:count}" -o table
```

### 6. (Optional) Configure AKS Diagnostics and Monitoring

No diagnostic settings or monitoring workspace are deployed by the template. If required for your environment:

```powershell
# Create a Log Analytics workspace
az monitor log-analytics workspace create \
  --resource-group <resource-group-name> \
  --workspace-name <workspace-name>

$workspaceId = az monitor log-analytics workspace show \
  --resource-group <resource-group-name> \
  --workspace-name <workspace-name> \
  --query id -o tsv

# Enable AKS monitoring add-on
az aks enable-addons \
  --resource-group <resource-group-name> \
  --name <aks-name> \
  --addons monitoring \
  --workspace-resource-id $workspaceId
```

---

## Cleanup

Delete the resource group to remove all deployed resources:

```powershell
az group delete --name <resource-group-name> --yes --no-wait
```

## Notes

1. `AzureBastionSubnet` must be at least `/26`.
2. AKS API server is private (`enablePrivateCluster = true`).
3. The user node pool is placed in the subnet with NAT Gateway association for explicit outbound internet access.
4. Review network ranges carefully to avoid overlap with existing on-premises or cloud networks.
