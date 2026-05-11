targetScope = 'resourceGroup'

@description('Deployment location for all resources.')
param location string = resourceGroup().location

@description('AKS cluster name.')
param aksName string = 'aks-private-001'

@description('Bastion host name.')
param bastionName string = 'bas-jump-001'

@description('AKS node VM size for both node pools.')
param nodeVmSize string = 'Standard_D4s_v5'

@description('Node count for the system node pool.')
@minValue(1)
param systemNodeCount int = 2

@description('Node count for the user node pool in the outbound subnet.')
@minValue(1)
param userNodeCount int = 2

@description('Kubernetes version for the AKS cluster. Leave empty to use default regional version.')
param kubernetesVersion string = ''

@description('AKS virtual network name.')
param aksVnetName string = 'vnet-aks-private'

@description('Address space for the AKS virtual network.')
param aksVnetAddressPrefix string = '10.10.0.0/16'

@description('AKS system node pool subnet CIDR.')
param aksSystemSubnetPrefix string = '10.10.1.0/24'

@description('AKS outbound subnet CIDR. This subnet is associated with a NAT Gateway for internet egress.')
param aksOutboundSubnetPrefix string = '10.10.2.0/24'

@description('Bastion virtual network name.')
param bastionVnetName string = 'vnet-bastion'

@description('Address space for the Bastion virtual network.')
param bastionVnetAddressPrefix string = '10.20.0.0/16'

@description('Azure Bastion subnet CIDR. AzureBastionSubnet must be at least /26.')
param bastionSubnetPrefix string = '10.20.0.0/26'

@description('AKS service CIDR.')
param serviceCidr string = '10.30.0.0/16'

@description('AKS DNS service IP. Must be within the service CIDR range.')
param dnsServiceIp string = '10.30.0.10'

@description('Managed Istio control plane revision. Must be supported in the target region.')
param istioRevision string = 'asm-1-29'

@description('Set to true to deploy a private Linux jumpbox VM in the Bastion VNet.')
param deployJumpbox bool = false

@description('Jumpbox VM name.')
param jumpboxVmName string = 'vm-jumpbox-001'

@description('Jumpbox subnet CIDR in the Bastion VNet.')
param jumpboxSubnetPrefix string = '10.20.1.0/24'

@description('Jumpbox VM size.')
param jumpboxVmSize string = 'Standard_B2s'

@description('Admin username for jumpbox VM.')
param jumpboxAdminUsername string = 'azureuser'

@description('SSH public key for jumpbox admin account. Required only when deployJumpbox is true.')
param jumpboxSshPublicKey string = ''

@description('Azure Container Registry name. Must be globally unique and 5-50 alphanumeric characters.')
param acrName string = 'acr${uniqueString(subscription().id, resourceGroup().id)}'

@description('Azure Container Registry SKU tier.')
@allowed([
	'Basic'
	'Standard'
	'Premium'
])
param acrSku string = 'Standard'

@description('Object IDs (service principals/managed identities) that should get AcrPush for CI/CD pipelines.')
param pipelinePrincipalObjectIds array = []

var aksSystemSubnetName = 'snet-aks-system'
var aksOutboundSubnetName = 'snet-aks-outbound'
var bastionSubnetName = 'AzureBastionSubnet'
var jumpboxSubnetName = 'snet-jumpbox'
var acrPullRoleDefinitionId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '7f951dda-4ed3-4680-a7ca-43fe172d538d')
var acrPushRoleDefinitionId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '8311e382-0749-4cb8-b61a-304f252e45ec')

resource aksNatPublicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
	name: '${aksName}-nat-pip'
	location: location
	sku: {
		name: 'Standard'
		tier: 'Regional'
	}
	properties: {
		publicIPAllocationMethod: 'Static'
		publicIPAddressVersion: 'IPv4'
	}
}

resource aksNatGateway 'Microsoft.Network/natGateways@2024-05-01' = {
	name: '${aksName}-natgw'
	location: location
	sku: {
		name: 'Standard'
	}
	properties: {
		publicIpAddresses: [
			{
				id: aksNatPublicIp.id
			}
		]
		idleTimeoutInMinutes: 10
	}
}

resource aksVnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
	name: aksVnetName
	location: location
	properties: {
		addressSpace: {
			addressPrefixes: [
				aksVnetAddressPrefix
			]
		}
		subnets: [
			{
				name: aksSystemSubnetName
				properties: {
					addressPrefix: aksSystemSubnetPrefix
				}
			}
			{
				name: aksOutboundSubnetName
				properties: {
					addressPrefix: aksOutboundSubnetPrefix
					natGateway: {
						id: aksNatGateway.id
					}
				}
			}
		]
	}
}

resource bastionVnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
	name: bastionVnetName
	location: location
	properties: {
		addressSpace: {
			addressPrefixes: [
				bastionVnetAddressPrefix
			]
		}
		subnets: [
			{
				name: bastionSubnetName
				properties: {
					addressPrefix: bastionSubnetPrefix
				}
			}
			{
				name: jumpboxSubnetName
				properties: {
					addressPrefix: jumpboxSubnetPrefix
					networkSecurityGroup: {
						id: jumpboxNsg.id
					}
				}
			}
		]
	}
}

resource jumpboxNsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
	name: '${jumpboxVmName}-nsg'
	location: location
	properties: {
		securityRules: [
			{
				name: 'Allow-Ssh-From-Bastion-Subnet'
				properties: {
					priority: 100
					direction: 'Inbound'
					access: 'Allow'
					protocol: 'Tcp'
					sourcePortRange: '*'
					destinationPortRange: '22'
					sourceAddressPrefix: bastionSubnetPrefix
					destinationAddressPrefix: '*'
				}
			}
			{
				name: 'Deny-Ssh-From-Other-Vnet-Sources'
				properties: {
					priority: 110
					direction: 'Inbound'
					access: 'Deny'
					protocol: 'Tcp'
					sourcePortRange: '*'
					destinationPortRange: '22'
					sourceAddressPrefix: 'VirtualNetwork'
					destinationAddressPrefix: '*'
				}
			}
		]
	}
}

resource aksToBastionPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-01-01' = {
	name: 'peer-${bastionVnet.name}'
	parent: aksVnet
	properties: {
		allowVirtualNetworkAccess: true
		allowForwardedTraffic: true
		allowGatewayTransit: false
		useRemoteGateways: false
		remoteVirtualNetwork: {
			id: bastionVnet.id
		}
	}
}

resource bastionToAksPeering 'Microsoft.Network/virtualNetworks/virtualNetworkPeerings@2024-01-01' = {
	name: 'peer-${aksVnet.name}'
	parent: bastionVnet
	properties: {
		allowVirtualNetworkAccess: true
		allowForwardedTraffic: true
		allowGatewayTransit: false
		useRemoteGateways: false
		remoteVirtualNetwork: {
			id: aksVnet.id
		}
	}
}

resource bastionPublicIp 'Microsoft.Network/publicIPAddresses@2024-05-01' = {
	name: '${bastionName}-pip'
	location: location
	sku: {
		name: 'Standard'
		tier: 'Regional'
	}
	properties: {
		publicIPAllocationMethod: 'Static'
		publicIPAddressVersion: 'IPv4'
	}
}

resource bastion 'Microsoft.Network/bastionHosts@2024-07-01' = {
	name: bastionName
	location: location
	sku: {
		name: 'Standard'
	}
	properties: {
		ipConfigurations: [
			{
				name: 'bastion-ipconfig'
				properties: {
					subnet: {
						id: '${bastionVnet.id}/subnets/${bastionSubnetName}'
					}
					publicIPAddress: {
						id: bastionPublicIp.id
					}
				}
			}
		]

    enableTunneling: true
	}
}

resource jumpboxNic 'Microsoft.Network/networkInterfaces@2024-05-01' = if (deployJumpbox) {
	name: '${jumpboxVmName}-nic'
	location: location
	properties: {
		ipConfigurations: [
			{
				name: 'ipconfig1'
				properties: {
					privateIPAllocationMethod: 'Dynamic'
					subnet: {
						id: '${bastionVnet.id}/subnets/${jumpboxSubnetName}'
					}
				}
			}
		]
	}
}

resource jumpboxVm 'Microsoft.Compute/virtualMachines@2024-07-01' = if (deployJumpbox) {
	name: jumpboxVmName
	location: location
	properties: {
		hardwareProfile: {
			vmSize: jumpboxVmSize
		}
		storageProfile: {
			imageReference: {
				publisher: 'Canonical'
				offer: '0001-com-ubuntu-server-jammy'
				sku: '22_04-lts-gen2'
				version: 'latest'
			}
			osDisk: {
				createOption: 'FromImage'
				managedDisk: {
					storageAccountType: 'StandardSSD_LRS'
				}
			}
		}
		osProfile: {
			computerName: jumpboxVmName
			adminUsername: jumpboxAdminUsername
			linuxConfiguration: {
				disablePasswordAuthentication: true
				ssh: {
					publicKeys: [
						{
							path: '/home/${jumpboxAdminUsername}/.ssh/authorized_keys'
							keyData: jumpboxSshPublicKey
						}
					]
				}
			}
		}
		networkProfile: {
			networkInterfaces: [
				{
					id: jumpboxNic.id
				}
			]
		}
		diagnosticsProfile: {
			bootDiagnostics: {
				enabled: true
			}
		}
	}
}

resource acr 'Microsoft.ContainerRegistry/registries@2023-06-01-preview' = {
	name: acrName
	location: location
	sku: {
		name: acrSku
	}
	properties: {
		adminUserEnabled: false
		anonymousPullEnabled: false
		publicNetworkAccess: 'Enabled'
	}
}

resource aks 'Microsoft.ContainerService/managedClusters@2025-05-01' = {
	name: aksName
	location: location
	identity: {
		type: 'SystemAssigned'
	}
	sku: {
		name: 'Base'
		tier: 'Standard'
	}
	properties: {
		dnsPrefix: '${aksName}-dns'
		kubernetesVersion: empty(kubernetesVersion) ? null : kubernetesVersion
		agentPoolProfiles: [
			{
				name: 'systemnp'
				count: systemNodeCount
				vmSize: nodeVmSize
				osType: 'Linux'
				type: 'VirtualMachineScaleSets'
				mode: 'System'
				vnetSubnetID: '${aksVnet.id}/subnets/${aksSystemSubnetName}'
			}
			{
				name: 'usernp'
				count: userNodeCount
				vmSize: nodeVmSize
				osType: 'Linux'
				type: 'VirtualMachineScaleSets'
				mode: 'User'
				vnetSubnetID: '${aksVnet.id}/subnets/${aksOutboundSubnetName}'
			}
		]
		apiServerAccessProfile: {
			enablePrivateCluster: true
			enablePrivateClusterPublicFQDN: false
		}
		networkProfile: {
			networkPlugin: 'azure'
			networkPluginMode: 'overlay'
			networkPolicy: 'azure'
			outboundType: 'loadBalancer'
			serviceCidr: serviceCidr
			dnsServiceIP: dnsServiceIp
		}
		serviceMeshProfile: {
			mode: 'Istio'
			istio: {
				revisions: [
					istioRevision
				]
			}
		}
	}
}

resource acrPullForAks 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
	name: guid(acr.id, 'acrpull', aks.name)
	scope: acr
	properties: {
		roleDefinitionId: acrPullRoleDefinitionId
		principalId: aks.properties.identityProfile.kubeletidentity.objectId
	}
}

resource acrPushForPipelines 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for principalObjectId in pipelinePrincipalObjectIds: {
	name: guid(acr.id, 'acrpush', principalObjectId)
	scope: acr
	properties: {
		roleDefinitionId: acrPushRoleDefinitionId
		principalId: principalObjectId
	}
}]

output aksId string = aks.id
output bastionId string = bastion.id
output aksVnetId string = aksVnet.id
output bastionVnetId string = bastionVnet.id
output jumpboxVmId string = deployJumpbox ? jumpboxVm.id : ''
output jumpboxPrivateIp string = deployJumpbox ? jumpboxNic!.properties.ipConfigurations[0].properties.privateIPAddress : ''
output acrId string = acr.id
output acrLoginServer string = acr.properties.loginServer
