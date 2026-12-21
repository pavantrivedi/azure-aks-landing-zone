# Contributing to azure-aks-landing-zone

Thanks for taking the time to look. This repository is a hub-and-spoke Azure landing zone in Terraform. Issues and pull
requests are welcome, from a typo to a design change.

## Before you start

- For anything bigger than a small fix, open an issue first so we can agree on the approach.
- Keep each pull request to one change. Small pull requests get reviewed faster.
- Never commit secrets, real account IDs, keys or customer data. Use placeholders.

## Run the checks locally

You need Terraform 1.6+, TFLint and Checkov. CI runs the same checks on every push and pull request, so running
them first saves a round trip:

```bash
terraform fmt -check -recursive
terraform -chdir=infra init -backend=false -input=false
terraform -chdir=infra validate
tflint --init && tflint --recursive --config "$PWD/.tflint.hcl"
checkov -d . --framework terraform --quiet
```

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Make the change, with tests or checks that prove it where that makes sense.
3. Update the README or `docs/` if behaviour or usage changes, and add a line under
   **Unreleased** in [CHANGELOG.md](CHANGELOG.md).
4. Open the pull request using the template. CI must be green before it is merged.

Commit messages follow the style already in the history: a short scope, a colon and what
changed, for example `CI: pin TFLint` or `README: explain the trade-offs`.

## Reporting security problems

Please do not open a public issue for a vulnerability. See [SECURITY.md](SECURITY.md).

## Code of conduct

This project follows the [Code of Conduct](CODE_OF_CONDUCT.md).
