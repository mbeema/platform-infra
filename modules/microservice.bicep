// ============================================================================
// REUSABLE MODULE — one microservice's runtime infra for ONE environment
// Repo: mbeema/platform-infra   Path: modules/microservice.bicep
//
// Provisions everything a service needs so the CI/CD pipeline can just deploy:
//   - Linux App Service plan
//   - Web App OR Function App (system-assigned managed identity)
//   - a 'staging' deployment slot (for slot-swap zero-downtime deploys)
//   - Application Insights
//   - Key Vault "Secrets User" RBAC for BOTH the app and its slot identities
//     (so @Microsoft.KeyVault(...) references resolve at runtime)
//   - a Storage account (Function Apps only)
// ============================================================================

@description('Logical service name, e.g. "orders".')
param serviceName string

@description('Environment name: dev | staging | prod.')
param environment string

@description('Azure region.')
param location string = resourceGroup().location

@description('Deployment kind.')
@allowed(['app', 'functionapp'])
param kind string = 'app'

@description('App Service plan SKU.')
param sku string = 'P1v3'

@description('Runtime stack. Container: "DOCKER|myacr.azurecr.io/orders:sha-abc". Code: "DOTNETCORE|8.0", "DOTNET-ISOLATED|8.0", "NODE|20-lts".')
param linuxFxVersion string = ''

@description('Name of the pre-existing Key Vault holding this service/env secrets.')
param keyVaultName string

// ---- Derived names -------------------------------------------------------
var namePrefix = '${serviceName}-${environment}'
var isFunction = kind == 'functionapp'
var kvSecretsUserRoleId = subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4633458b-17de-408a-b874-0445c86b69e6')

// ---- Existing Key Vault (secrets are managed outside IaC) -----------------
resource kv 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: keyVaultName
}

// ---- Storage (Function Apps require it) -----------------------------------
resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = if (isFunction) {
  name: toLower(take(replace('st${serviceName}${environment}', '-', ''), 24))
  location: location
  sku: { name: 'Standard_LRS' }
  kind: 'StorageV2'
  properties: {
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
  }
}

// ---- Observability --------------------------------------------------------
resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: 'appi-${namePrefix}'
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
  }
}

// ---- App Service plan -----------------------------------------------------
resource plan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: 'plan-${namePrefix}'
  location: location
  sku: { name: sku }
  kind: 'linux'
  properties: { reserved: true } // Linux
}

// ---- Base app settings (extended for Function Apps) -----------------------
var baseAppSettings = [
  {
    name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
    value: appInsights.properties.ConnectionString
  }
  {
    name: 'ASPNETCORE_ENVIRONMENT'
    value: environment
  }
]

var functionAppSettings = isFunction ? [
  {
    name: 'AzureWebJobsStorage'
    value: 'DefaultEndpointsProtocol=https;AccountName=${storage.name};AccountKey=${storage.listKeys().keys[0].value};EndpointSuffix=${az.environment().suffixes.storage}'
  }
  {
    name: 'FUNCTIONS_EXTENSION_VERSION'
    value: '~4'
  }
  {
    name: 'FUNCTIONS_WORKER_RUNTIME'
    value: 'dotnet-isolated'
  }
] : []

var mergedSettings = concat(baseAppSettings, functionAppSettings)

// ---- The site (Web App or Function App) -----------------------------------
resource site 'Microsoft.Web/sites@2023-12-01' = {
  name: namePrefix
  location: location
  kind: isFunction ? 'functionapp,linux' : 'app,linux'
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    siteConfig: {
      linuxFxVersion: linuxFxVersion
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      alwaysOn: !isFunction
      healthCheckPath: '/health'
      appSettings: mergedSettings
    }
  }
}

// ---- Staging slot (target for deploy-then-swap) ---------------------------
resource slot 'Microsoft.Web/sites/slots@2023-12-01' = {
  parent: site
  name: 'staging'
  location: location
  kind: isFunction ? 'functionapp,linux' : 'app,linux'
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    siteConfig: {
      linuxFxVersion: linuxFxVersion
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      alwaysOn: !isFunction
      healthCheckPath: '/health'
      appSettings: mergedSettings
    }
  }
}

// ---- Key Vault access for BOTH identities ---------------------------------
// The staging slot has its OWN managed identity, so it must be granted too —
// otherwise Key Vault references fail in the slot before the swap.
resource siteKvAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: kv
  name: guid(kv.id, site.id, kvSecretsUserRoleId)
  properties: {
    roleDefinitionId: kvSecretsUserRoleId
    principalId: site.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource slotKvAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: kv
  name: guid(kv.id, slot.id, kvSecretsUserRoleId)
  properties: {
    roleDefinitionId: kvSecretsUserRoleId
    principalId: slot.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// ---- Outputs --------------------------------------------------------------
output siteName string = site.name
output defaultHostName string = site.properties.defaultHostName
output principalId string = site.identity.principalId
output slotPrincipalId string = slot.identity.principalId
