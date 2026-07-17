# platform-infra — Infrastructure as Code (Bicep)

Provisions the Azure runtime for every microservice, per environment, so the
CI/CD pipelines only have to *deploy code/images* — never create resources.

```
platform-infra/
├─ main.bicep                     roll-up: provisions ALL services for one env
├─ modules/
│  └─ microservice.bicep          one service: plan + app/function + slot +
│                                  App Insights + Key Vault RBAC (+ storage)
└─ environments/
   ├─ dev.bicepparam              service list + Key Vault for dev
   ├─ staging.bicepparam          (copy of dev with staging values)
   └─ prod.bicepparam             (copy of dev with prod values)
```

## What each service gets

- Linux **App Service plan**
- **Web App** or **Function App** with a **system-assigned managed identity**
- A **`staging` deployment slot** (its own identity) — the swap target
- **Application Insights** wired via connection string
- **Key Vault "Secrets User"** RBAC for *both* the app and the slot identity, so
  `@Microsoft.KeyVault(...)` app settings resolve at runtime
- **Storage account** (Function Apps only)

## Deploy

```bash
az deployment group create \
  -g rg-platform-dev \
  -f main.bicep \
  -p environments/dev.bicepparam
```

## Onboarding a new microservice

1. Add one entry to `services` in each environment `.bicepparam`:
   ```bicep
   { name: 'inventory', kind: 'app', linuxFxVersion: 'DOCKER|myacr.azurecr.io/inventory:latest' }
   ```
2. Re-run the `az deployment group create` for each environment.
3. Create the repo from the service template (thin `ci.yml` + `appsettings.template.json`).
4. Merge to `main` → builds once, promotes through all environments.

## Design notes for the long term

- **The staging slot needs its own Key Vault role assignment.** A slot has a
  separate managed identity; skip this and secrets resolve on production but
  fail on the slot *before* the swap — a nasty, intermittent-looking bug.
- **Secrets are NOT in Bicep.** IaC creates the Key Vault access, not the secret
  values. Values are written to Key Vault out of band (portal/CLI/rotation job),
  keeping secrets out of source control and state.
- **One plan per service** here for isolation; consolidate services onto a
  shared plan later if cost matters, by parameterizing `serverFarmId`.
- **State/idempotency:** Bicep is declarative — re-running reconciles drift.
  Keep these deployments in their own pipeline, gated like the app pipelines.
