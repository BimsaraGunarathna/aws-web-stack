# Architecture

Two diagrams: **components** (what runs and talks to what), and **network
topology** (VPC, subnets, routing).

## Components

```mermaid
flowchart TB
  user([Internet user])

  subgraph aws[AWS account · region: us-east-1]
    subgraph vpc["VPC 10.0.0.0/16"]
      alb["ALB<br/>HTTP :80<br/>(alb-sg)"]
      tg["Target Group<br/>HTTP :80"]

      subgraph asg["Auto Scaling Group · 2–4 EC2 · Amazon Linux 2023 · Nginx"]
        ec2a["EC2 · AZ-a<br/>(instance-sg)"]
        ec2b["EC2 · AZ-b<br/>(instance-sg)"]
      end

      rds[("RDS PostgreSQL<br/>:5432 · encrypted<br/>(db-sg)")]
      vpce_sm["VPCE: Secrets Manager<br/>(vpce-sg)"]
      vpce_kms["VPCE: KMS<br/>(vpce-sg)"]
      nat["NAT Gateway"]
      igw["Internet Gateway"]
    end

    sm[["Secrets Manager<br/>DB creds JSON<br/>{username, password}"]]
    kms[["KMS keys<br/>flow-logs · db"]]
    cw["CloudWatch<br/>dashboard · 5xx alarm · flow logs"]
    iam(("IAM role<br/>SSM + CW agent<br/>+ scoped secret/KMS"))
  end

  s3[("S3<br/>remote state + .tflock")]

  user -->|":80"| igw --> alb
  alb --> tg --> ec2a & ec2b
  ec2a & ec2b -->|":5432"| rds
  ec2a & ec2b -->|":443 GetSecretValue"| vpce_sm --> sm
  ec2a & ec2b -->|":443 Decrypt"| vpce_kms --> kms
  ec2a & ec2b -.->|outbound| nat --> igw
  sm <-.-> kms
  rds <-.-> kms
  ec2a & ec2b -.-> cw
  alb -.-> cw
  ec2a & ec2b -.- iam
  asg -.->|"state ops"| s3
```

**Modules** map onto this as: `network` (VPC, subnets, IGW, NAT, flow logs),
`security` (the four SGs — ALB, instance, DB, VPC endpoints), `compute` (ALB,
target group, launch template, ASG, scaling policy, CW dashboard/alarm,
instance IAM role + scoped DB-secret/KMS policy), `database` (RDS, KMS,
Secrets Manager), `endpoints` (Interface VPC endpoints for Secrets Manager and
KMS with resource policies scoped to the specific secret/key ARN).

**Security chain** — each tier accepts traffic only from the tier in front of
it; no CIDRs in instance/DB/VPCE ingress:

```mermaid
flowchart LR
  internet[Internet<br/>0.0.0.0/0] -->|":80"| albsg[alb-sg]
  albsg -->|"sg-ref :80"| instsg[instance-sg]
  instsg -->|"sg-ref :5432"| dbsg[db-sg]
  instsg -->|"sg-ref :443"| vpcesg[vpce-sg]
```

**Credential flow** — EC2 fetches the RDS username/password without ever
leaving the VPC. Four independent layers gate the path:

```mermaid
flowchart LR
  ec2[EC2 instance role] -->|"GetSecretValue"| vpce[Secrets Manager VPCE]
  vpce -->|"resource policy:<br/>only this secret ARN"| sm[Secrets Manager]
  sm -->|"kms:Decrypt via<br/>kms:ViaService"| kmsk[Customer KMS key]
  ec2 -.->|"IAM: scoped to one<br/>secret + one key"| vpce
```

1. **SG** — only the instance SG can reach the endpoint on :443.
2. **IAM** — the role allows `GetSecretValue` on one ARN and `kms:Decrypt` on
   one key, gated by `kms:ViaService = secretsmanager.<region>.amazonaws.com`.
3. **Endpoint resource policy** — even if a broader IAM permission existed
   elsewhere, this VPC's endpoint refuses calls to other secrets/keys.
4. **KMS key policy** — delegates to IAM; the gated `kms:Decrypt` is the only
   path in.

The secret stores `{"username": "...", "password": "..."}` JSON, matching the
format expected by AWS-managed PostgreSQL rotation Lambdas (rotation itself is
not enabled in this stack but can be added without restructuring).

## Network topology

```mermaid
flowchart TB
  igw["Internet Gateway"]

  subgraph vpc["VPC · 10.0.0.0/16"]
    direction TB

    subgraph az_a["AZ us-east-1a"]
      pub_a["Public subnet<br/>10.0.0.0/24"]
      priv_a["Private subnet<br/>10.0.100.0/24"]
    end

    subgraph az_b["AZ us-east-1b"]
      pub_b["Public subnet<br/>10.0.1.0/24"]
      priv_b["Private subnet<br/>10.0.101.0/24"]
    end

    nat["NAT Gateway<br/>+ EIP"]
    rt_pub["Public route table<br/>0.0.0.0/0 → IGW"]
    rt_priv["Private route table<br/>0.0.0.0/0 → NAT"]
  end

  pub_a --- rt_pub
  pub_b --- rt_pub
  priv_a --- rt_priv
  priv_b --- rt_priv
  rt_pub --> igw
  nat --> rt_pub
  rt_priv --> nat
  pub_a -.hosts.-> nat
```

**Subnet purposes**

| Subnet | CIDR | AZ | Hosts |
|---|---|---|---|
| public-a | 10.0.0.0/24 | us-east-1a | ALB, NAT Gateway |
| public-b | 10.0.1.0/24 | us-east-1b | ALB |
| private-a | 10.0.100.0/24 | us-east-1a | EC2 (ASG), RDS subnet group |
| private-b | 10.0.101.0/24 | us-east-1b | EC2 (ASG), RDS subnet group |

CIDRs are derived (`cidrsubnet(vpc_cidr, 8, ...)`); `az_count` defaults to 2
and is validated `>= 2` so the ALB and the RDS subnet group always span two
AZs.

**Routing**

- **Public RT** — `0.0.0.0/0` → IGW. Attached to both public subnets.
- **Private RT** — `0.0.0.0/0` → NAT. Attached to both private subnets.
- The NAT lives in **one** public subnet (single-AZ — a deliberate cost
  trade-off; production should run one NAT per AZ).

**Observability** — VPC Flow Logs (KMS-encrypted CloudWatch log group)
capture all VPC traffic for auditing; ALB and EC2 metrics feed a CloudWatch
dashboard with a 5xx alarm.
