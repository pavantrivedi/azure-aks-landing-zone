<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/header-dark.svg">
  <img src="docs/assets/header.svg" alt="azure-aks-landing-zone" width="100%">
</picture>

[![ci](https://github.com/pavantrivedi/azure-aks-landing-zone/actions/workflows/terraform-ci.yml/badge.svg)](https://github.com/pavantrivedi/azure-aks-landing-zone/actions/workflows/terraform-ci.yml)
[![release](https://img.shields.io/github/v/release/pavantrivedi/azure-aks-landing-zone)](https://github.com/pavantrivedi/azure-aks-landing-zone/releases)
![license](https://img.shields.io/badge/license-MIT-blue)

A hub-and-spoke Azure environment in Terraform for running a containerised product on AKS, with the
supporting pieces most teams end up needing: a WAF in front, private-only data services, an
event-driven side path, guardrails and cost alerts. Dev and prod come from the same code with different
settings, and promotion between them goes through an Azure DevOps pipeline with an approval gate.

Nothing here uses a password, connection string or storage key. Every hop authenticates with Entra ID
or a managed identity.

## Architecture

```mermaid
flowchart LR
    User((Users)) --> AGW["Application Gateway<br/>WAF v2, OWASP 3.2"]

    subgraph Hub["Hub VNet"]
        DNS["Private DNS zones<br/>Key Vault, Service Bus, Blob, PostgreSQL"]
    end

    subgraph Spoke["Spoke VNet"]
        AGW --> AKS["AKS<br/>Entra ID + Azure RBAC<br/>workload identity, Cilium<br/>3 zones, autoscaling"]
        AKS -->|private endpoint| KV[Key Vault]
        AKS -->|VNet injection| PG["PostgreSQL Flexible<br/>zone-redundant HA<br/>Entra auth only"]
        ACA["Container Apps<br/>internal API"] -->|managed identity| SB[Service Bus queue]
        SB --> FN["Function app<br/>Flex Consumption"]
    end

    Hub <-->|peering| Spoke
    AKS -.-> LAW[Log Analytics +<br/>App Insights]
    FN -.-> LAW
    LAW --> AG[Alerts to on-call]
```

## What is in it

| Area | Implementation |
| --- | --- |
| Network | Hub-and-spoke VNets, peering, one subnet per role, NSG on every subnet, private DNS zones in the hub linked to both VNets |
| Ingress | Application Gateway WAF_v2 across 3 zones, OWASP 3.2 and bot rules, TLS 1.2+ policy, managed by the AGIC add-on |
| Compute | AKS with Azure CNI overlay and Cilium, system and user node pools autoscaling across 3 zones, encryption at host, ephemeral OS disks, patch auto-upgrade in a Sunday window |
| Identity | Entra ID integration with Azure RBAC, local accounts disabled, workload identity and OIDC issuer, Key Vault CSI driver with rotation |
| Secrets | Key Vault with RBAC, purge protection, public access off, private endpoint, audit logs to Log Analytics |
| Database | PostgreSQL 16 Flexible Server in a delegated subnet, Entra-only auth, zone-redundant HA and geo-redundant backups in prod, 35-day PITR, TLS enforced |
| Event-driven | Service Bus queue with dead-lettering (Premium + private endpoint in prod), Flex Consumption Function consuming it, internal Container App publishing to it, all key-less |
| Governance | Azure Policy on the workload resource group: allowed locations, required tags, no privileged pods in AKS (Audit in dev, Deny in prod) |
| Cost | Monthly budget with forecast (80%) and actual (100%) alerts, Log Analytics daily cap set per environment, Burstable database and scale-to-zero gateway in dev |
| Observability | Log Analytics, workspace-based App Insights for traces, managed Prometheus metrics, CPU alerts on AKS and PostgreSQL and a dead-letter alert on the Service Bus queue, all routed to an on-call action group with a runbook section each |
| Delivery | GitHub Actions runs fmt, a provider lock-file check, validate, TFLint and Checkov on every PR; Azure DevOps installs the pinned Terraform version, then plans and applies dev, then prod after approval, using OIDC service connections |

## Environments

| Setting | dev | prod |
| --- | --- | --- |
| AKS API server | Public, limited to listed IPs | Private |
| AKS SKU | Free | Standard (uptime SLA) |
| WAF | Detection | Prevention |
| PostgreSQL | Burstable, no HA | General Purpose, zone-redundant HA, geo backups |
| Service Bus | Standard | Premium with private endpoint |
| Pod security policy | Audit | Deny |
| Log retention | 30 days | 90 days |
| Log Analytics daily cap | 5 GB | 50 GB |

Adding QA or UAT is a new `env/<name>.tfvars` and `env/<name>.backend.hcl` plus one more stage in
`azure-pipelines.yml`.

## Layout

```
infra/                 root module: resource groups, module wiring, alerts
  env/                 per-environment tfvars and backend config
modules/
  network/             hub and spoke VNets, subnets, NSGs, peering, private DNS
  aks/                 ACR, Application Gateway + WAF, AKS, node pools, role assignments
  data/                Key Vault, PostgreSQL Flexible Server
  messaging/           Service Bus, Function app, Container Apps
  governance/          Azure Policy assignments, budget
  monitoring/          Log Analytics, App Insights, action group
pipelines/
  stage.yml            plan and apply stage template used by azure-pipelines.yml
  setup-terraform.yml  installs the exact TF_VERSION, checksum-verified, before init
docs/runbook.md        alert runbooks and the incident review template
```

## Run it

Requires Terraform 1.6+, the Azure CLI, and a storage account for state.

```bash
az login
az feature register --namespace Microsoft.Compute --name EncryptionAtHost   # once per subscription

cd infra
export TF_VAR_subscription_id=<subscription-id>
export TF_VAR_platform_admin_group_object_id=<entra-group-object-id>
export TF_VAR_platform_admin_group_name=<entra-group-name>
export TF_VAR_oncall_emails='["you@example.com"]'

terraform init -backend-config=env/dev.backend.hcl
terraform plan  -var-file=env/dev.tfvars -out=tfplan
terraform apply tfplan
```

> **Cost note:** Application Gateway WAF_v2, AKS nodes and PostgreSQL bill by the hour even when idle.
> Destroy dev when you are not using it.

## Security scan

Checkov: 157 passed, 0 failed. 15 checks are skipped on purpose, each with the reason written next to
the resource (search for `checkov:skip`). The main ones: customer-managed keys are left out because
nothing here needs them for compliance, and dev Service Bus stays on the Standard tier, which cannot
take a private endpoint.

## What CI proves, and what it does not

- **Every push and pull request:** `terraform fmt`, `terraform validate`, TFLint with the azurerm ruleset
  and a Checkov scan. A formatting slip, an invalid reference or a new security finding fails the build.
- **Provider lock file:** CI regenerates `infra/.terraform.lock.hcl` for `linux_amd64` and `darwin_arm64`
  and fails if the committed file is missing or differs, so every run uses the same, hash-checked provider.
- **Not in CI:** `plan` and `apply` against a real subscription. Those need Azure credentials, so they run
  in the Azure DevOps pipeline (`azure-pipelines.yml`) against your own subscription, dev first, then prod
  after an approval.

## Known trade-offs

The first things I would change for a real production rollout:

- **No Azure Firewall in the hub.** Egress goes out through the AKS load balancer. A regulated workload
  should route egress through Azure Firewall with a user-defined route.
- **HTTP placeholder on the gateway.** AGIC replaces it with HTTPS listeners from Ingress objects, using
  certificates from Key Vault. Front Door in front of the gateway would add global failover and caching.
- **Single region.** Geo-redundant database backups cover regional loss for data, not for compute. A
  second region needs a second spoke and ACR geo-replication.
- **One subscription.** A full landing zone separates platform and workload subscriptions under
  management groups; here the hub and spoke are resource groups in the same subscription.
- **Container Apps DNS.** The internal environment needs a private DNS record for its static IP before
  other VNets can resolve it.

## Changelog

[CHANGELOG.md](CHANGELOG.md) records what changed in each release.

## License

MIT
