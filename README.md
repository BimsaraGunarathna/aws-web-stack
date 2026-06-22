# Scalable Web Application Infrastructure (Terraform / AWS)

Auto-scaling Nginx behind an ALB, managed PostgreSQL (RDS), tiered security
groups, remote state in S3.

## Architecture

Traffic flows strictly `internet → ALB → instances → DB`. Each SG accepts
traffic *only* from the tier in front of it (never from a CIDR). Instances and
RDS have no public IPs; outbound goes via a NAT gateway.

Modules: `modules/{network,security,compute,database}` — VPC + subnets + NAT;
three tiered SGs; ALB + ASG + launch template + scaling + CloudWatch
alarm/dashboard; RDS + KMS + Secrets-Manager-stored password.

See [ARCHITECTURE.md](ARCHITECTURE.md) for full component and network-topology
diagrams.

## Test locally

Only prerequisite is **Docker**. Builds a pinned toolbox image (Terraform,
tflint, trivy, checkov) and runs fmt + validate + tflint + `terraform test`
(mocked, offline, no AWS credentials needed) plus advisory trivy/checkov scans:

```bash
./validate.sh
```

Set `STRICT_SECURITY=1` to make trivy/checkov gating.

## Deploy to AWS

### 1. Credentials

Configure an AWS profile with permission to create VPC/EC2/ELB/RDS/IAM/KMS/
Secrets-Manager/S3 resources. For a least-privilege setup, the JSON policies
in [`iam/`](iam/) define a scoped deployer role + base user — paste them into
the IAM console (or `aws iam create-policy --policy-document file://...`) and
assume the role before running Terraform.

### 2. Bootstrap remote state (one time, per region)

Creates the S3 bucket Terraform stores state in. Locking uses a `.tflock`
object in the same bucket — no DynamoDB needed.

```bash
cd bootstrap
terraform init
terraform apply \
  -var="aws_region=<region>" \
  -var="state_bucket_name=<globally-unique-bucket>"
cd ..
```

### 3. Init the backend

`backend.tf` omits `bucket` and `region` on purpose (bucket names are global,
and a region mismatch produces a 301 on every S3 op). Pass them at init time:

```bash
cp backend.hcl.example backend.hcl   # edit bucket= and region=
terraform init -backend-config=backend.hcl
```

(Or pass `-backend-config="bucket=..." -backend-config="region=..."` inline.)

### 4. Plan and apply

```bash
terraform plan  -var-file=environments/dev.tfvars -var="aws_region=<region>"
terraform apply -var-file=environments/dev.tfvars -var="aws_region=<region>"
```

RDS takes several minutes. When apply finishes:

```bash
terraform output load_balancer_url
```

Refreshing the page shows the serving instance ID and AZ, so you can see the
ALB rotate between instances.

### 5. Tear down

RDS deletion protection is on by default — disable it with an apply first:

```bash
terraform apply   -var-file=environments/dev.tfvars -var="aws_region=<region>" -var="db_deletion_protection=false"
terraform destroy -var-file=environments/dev.tfvars -var="aws_region=<region>" -var="db_deletion_protection=false"
```

Bootstrap resources (the state bucket) are kept separately; delete with
`cd bootstrap && terraform destroy -var=...` only if you no longer need state.

## Environments

Per-env sizing lives in `environments/{dev,prod}.tfvars`
(plus `free-tier.tfvars` for restricted Free-plan accounts). To isolate state
per env, use workspaces:

```bash
terraform workspace new prod && terraform workspace select prod
terraform apply -var-file=environments/prod.tfvars
```

## Key variables

| Variable | Default | Purpose |
|---|---|---|
| `aws_region` | `us-east-1` | Region |
| `instance_type` | `t3.micro` | App instance size |
| `min_size` / `desired_capacity` / `max_size` | `2` / `2` / `4` | ASG bounds |
| `cpu_target` | `50` | ASG target-tracking CPU % |
| `db_engine` / `db_engine_version` | `postgres` / `16` | `postgres` (5432) or `mysql` (3306) |
| `db_instance_class` / `db_allocated_storage` | `db.t3.micro` / `20` | RDS size and GB |
| `db_multi_az` | `false` | RDS standby in 2nd AZ |
| `db_deletion_protection` | `true` | Block accidental RDS deletion |
| `db_backup_retention_period` | `0` | Backup days (raise for prod) |
| `db_performance_insights_enabled` | `false` | Perf Insights (enable for prod) |

## Cost

Not free-tier. NAT gateway, ALB, and RDS bill hourly — destroy when done.

## Production hardening

Documented demo trade-offs to flip before production:

- One NAT per AZ (currently single-AZ).
- RDS: `db_multi_az = true`, `db_skip_final_snapshot = false`,
  `db_backup_retention_period >= 7`, `db_performance_insights_enabled = true`.
- Lock down the state bucket policy and split state per environment.

trivy/checkov findings that match these trade-offs are listed with rationale
in `.checkov.yaml` / `.trivyignore`.
