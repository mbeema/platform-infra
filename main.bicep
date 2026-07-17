// ============================================================================
// ENVIRONMENT ROLL-UP — provisions ALL services for one environment
// Repo: mbeema/platform-infra   Path: main.bicep
//
// Onboarding a new microservice = add one entry to the `services` array in the
// environment .bicepparam file. No new pipeline, no bespoke infra.
//
// Deploy:
//   az deployment group create \
//     -g rg-platform-dev \
//     -f main.bicep \
//     -p environments/dev.bicepparam
// ============================================================================

@description('Environment name: dev | staging | prod.')
param environment string

@description('Azure region.')
param location string = resourceGroup().location

@description('Pre-existing Key Vault for this environment.')
param keyVaultName string

@description('''
List of services to provision. Each item:
  {
    name: string                // e.g. 'orders'
    kind: 'app' | 'functionapp' // optional, default 'app'
    sku: string                 // optional, default 'P1v3'
    linuxFxVersion: string      // optional, runtime/stack string
  }
''')
param services array

module microservice 'modules/microservice.bicep' = [for svc in services: {
  name: 'deploy-${svc.name}-${environment}'
  params: {
    serviceName: svc.name
    environment: environment
    location: location
    keyVaultName: keyVaultName
    kind: svc.?kind ?? 'app'
    sku: svc.?sku ?? 'P1v3'
    linuxFxVersion: svc.?linuxFxVersion ?? ''
  }
}]

output provisioned array = [for (svc, i) in services: {
  name: svc.name
  host: microservice[i].outputs.defaultHostName
}]
