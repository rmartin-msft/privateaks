using './main.bicep'

param location = 'swedencentral'

param aksName = 'aks-private-001'
param bastionName = 'bas-jump-001'

param nodeVmSize = 'Standard_D4s_v5'
param systemNodeCount = 2
param userNodeCount = 2

// Leave empty to use the regional AKS default version
param kubernetesVersion = ''
param istioRevision = 'asm-1-29'

param aksVnetName = 'vnet-aks-private'
param aksVnetAddressPrefix = '10.10.0.0/16'
param aksSystemSubnetPrefix = '10.10.1.0/24'
param aksOutboundSubnetPrefix = '10.10.2.0/24'

param bastionVnetName = 'vnet-bastion'
param bastionVnetAddressPrefix = '10.20.0.0/16'
param bastionSubnetPrefix = '10.20.0.0/26'

param serviceCidr = '10.30.0.0/16'
param dnsServiceIp = '10.30.0.10'

// Azure Container Registry settings
param acrName = 'acrprivateaks001'
param acrSku = 'Standard'
param pipelinePrincipalObjectIds = [
	// Add Azure DevOps/GitHub service principal object IDs here for AcrPush
]

// Jumpbox settings (set deployJumpbox to true and provide your SSH public key to deploy)
param deployJumpbox = true
param jumpboxVmName = 'vm-jumpbox-001'
param jumpboxSubnetPrefix = '10.20.1.0/24'
param jumpboxVmSize = 'Standard_B2s'
param jumpboxAdminUsername = 'robert'
param jumpboxSshPublicKey = 'ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQDaPN11scB0fT3tMBWztBUHrMlIa9MuJrERDtFByhjAQx6Y3XO2zhImiYRIb35aqlqUG6cbq7nSrYQGO7U2SN2Izcy1yUbzZM3dc+WPEYhCZrIvMr3rTX+jTV000wWucuBUnFyMfkmTfy66r9KSnIsXecy3EYJMdxvmuxIqrTyvpXJLpZV/m5nrpJn85YevsDdq3GNr6qoCH1yNa0oUSM8IAOPHN8FfjJLxg/ekDRlGC4IGLS594LzvORLWfG/Idc5DQxXQlIJnml9mP12Sa35yU01RKvFRRvsbZd10DP52NYolOuvpdVQ6LZG7IbG1eFNEF9OxydiZluRuT0E+jqtv'
