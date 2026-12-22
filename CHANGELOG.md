# Changelog

All notable changes to this project are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

- Upgraded to the azurerm 5 provider: Key Vault uses `rbac_authorization_enabled`, private DNS links reference zones by ID, AKS declares manual node provisioning, and the retired ACR content-trust setting is removed (documented Checkov skip).
- CI uses the same action versions as the other repositories, and a release workflow publishes a GitHub Release when a version tag is pushed.
- The README says what CI checks and what it does not (no `plan` or `apply` against a real subscription in CI).
- Header image and project files: CONTRIBUTING, SECURITY, CODE_OF_CONDUCT, issue and pull request templates, CODEOWNERS, Dependabot.

## [1.0.0] - 2026-12-16

First tagged release. See the [release notes](https://github.com/pavantrivedi/azure-aks-landing-zone/releases/tag/v1.0.0).

[Unreleased]: https://github.com/pavantrivedi/azure-aks-landing-zone/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/pavantrivedi/azure-aks-landing-zone/releases/tag/v1.0.0
