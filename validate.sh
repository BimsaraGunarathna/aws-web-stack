#!/usr/bin/env bash
# Run the full verification suite inside the pinned Docker container.
# Requires Docker; no local Terraform/tflint/trivy/checkov needed.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: Docker is required. Install Docker and re-run." >&2
  exit 1
fi

docker build -t tf-ci .
# Bind-mount the live tree and run as the current user so no root-owned files
# (e.g. .terraform/) are left behind on the host.
exec docker run --rm \
  -e HOME=/tmp \
  -u "$(id -u):$(id -g)" \
  -v "$PWD":/work -w /work \
  tf-ci
