# Remote state in S3 with native S3 state locking (use_lockfile).
#
# `bucket` and `region` are intentionally NOT set here. S3 bucket names are
# globally unique, and the backend's region MUST match the bucket's actual
# region (a mismatch produces a 301 redirect on every operation), so both have
# to come from the operator at init time. Backend blocks cannot reference
# variables, so we keep the unchanging settings (key, locking, encryption) here
# and supply the per-deployment values via -backend-config. Two equivalent
# options:
#
#   # 1) Inline:
#   terraform init \
#     -backend-config="bucket=<your-bucket>" \
#     -backend-config="region=<your-region>"
#
#   # 2) From a file (copy backend.hcl.example -> backend.hcl, edit, then):
#   terraform init -backend-config=backend.hcl
#
# Create the bucket once via ./bootstrap. Locking uses a .tflock object in the
# bucket (Terraform >= 1.10); no DynamoDB table is required.
terraform {
  backend "s3" {
    key          = "webapp/terraform.tfstate"
    use_lockfile = true
    encrypt      = true
  }
}
