// Environment parameters — STAGING. One file per environment (dev/staging/prod).
// Onboarding a service = add one line to `services`.
using '../main.bicep'

param environment = 'staging'
param keyVaultName = 'kv-platform-staging'

param services = [
  // Container-based Web App (uses reusable-build.yml + reusable-deploy.yml)
  {
    name: 'orders'
    kind: 'app'
    sku: 'P1v3'
    linuxFxVersion: 'DOCKER|myacr.azurecr.io/orders:sha-staging'
  }
  // Zip-based Function App (uses reusable-build-zip.yml + reusable-deploy-zip.yml)
  {
    name: 'payments'
    kind: 'functionapp'
    sku: 'P1v3'
    linuxFxVersion: 'DOTNET-ISOLATED|8.0'
  }
]
