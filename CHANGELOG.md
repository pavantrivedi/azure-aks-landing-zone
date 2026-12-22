# Changelog

All notable changes to this project are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

- Upgraded to the azurerm 5 provider: Key Vault uses `rbac_authorization_enabled`, private DNS links reference zones by ID, AKS declares manual node provisioning, and the retired ACR content-trust setting is removed (documented Checkov skip).
- CI uses the same action versions as the other repositories, and a release workflow publishes a GitHub Release when a version tag is pushed.
- The README says what CI checks and what it does not (no `plan` or `apply` against a real subscription in CI).
- Header image and Dependabot.
- The Azure DevOps pipeline installs the exact Terraform version in `TF_VERSION` (checksum-verified) before every `init`; it was declared but never installed, so the hosted image's version ran.
- Prod has its own Log Analytics daily cap (`log_daily_quota_gb`: 5 GB dev, 50 GB prod) instead of inheriting the module default of 5 GB.
- Added the Service Bus dead-letter alert the runbook already described (`DeadletteredMessages` on the `orders` queue, to the on-call action group), and fixed the PostgreSQL alert's runbook link.
- Committed `infra/.terraform.lock.hcl` (linux_amd64 and darwin_arm64); CI fails if it is missing or stale, and `init` runs with `-lockfile=readonly`.
- GitHub Actions are pinned to full commit SHAs with the version in a comment; `setup-tflint` is v6.3.2 with TFLint pinned to v0.66.0.
- Removed the contributing guide, security policy, code of conduct, issue and pull request templates and CODEOWNERS added after 1.0.0. This is a single-maintainer project.

## [1.0.0] - 2026-12-16

First tagged release. See the [release notes](https://github.com/pavantrivedi/azure-aks-landing-zone/releases/tag/v1.0.0).

[Unreleased]: https://github.com/pavantrivedi/azure-aks-landing-zone/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/pavantrivedi/azure-aks-landing-zone/releases/tag/v1.0.0
