#!/usr/bin/env bash
# Verification suite. Runs inside the pinned Docker toolbox (see Dockerfile).
#   Hard gates: fmt, validate, tflint, terraform test.
#   Advisory:   trivy, checkov  (set STRICT_SECURITY=1 to gate the build on them).
set -euo pipefail

echo "==> terraform: $(terraform version | head -1)"

echo "==> terraform fmt (check)"
terraform fmt -check -recursive

echo "==> terraform init (no backend)"
# Discard any real backend cache from a developer's prior `terraform init`, so
# validation (esp. `terraform test`) never touches a live remote state backend.
rm -rf .terraform
terraform init -backend=false -input=false >/dev/null

echo "==> terraform validate"
terraform validate

echo "==> tflint"
tflint --init
tflint --recursive

echo "==> terraform test (mocked, offline)"
terraform test

echo "==> trivy config scan"
trivy config . || { [ "${STRICT_SECURITY:-0}" = "1" ] && exit 1 || echo "   (advisory)"; }

echo "==> checkov"
checkov -d . --config-file .checkov.yaml || { [ "${STRICT_SECURITY:-0}" = "1" ] && exit 1 || echo "   (advisory)"; }

echo ""
echo "==> done. Hard gates passed."
