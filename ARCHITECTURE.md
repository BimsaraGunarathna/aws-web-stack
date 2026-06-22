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
      nat["NAT Gateway"]
      igw["Internet Gateway"]
    end

    sm[["Secrets Manager<br/>DB master password"]]
    kms[["KMS keys<br/>flow-logs · db"]]
    cw["CloudWatch<br/>dashboard · 5xx alarm · flow logs"]
    iam(("IAM role<br/>SSM + CW agent"))
  end

  s3[("S3<br/>remote state + .tflock")]

  user -->|":80"| igw --> alb
  alb --> tg --> ec2a & ec2b
  ec2a & ec2b -->|":5432"| rds
  ec2a & ec2b -.->|outbound| nat --> igw
  rds <-.->|password| sm
  sm <-.-> kms
  rds <-.-> kms
  ec2a & ec2b -.-> cw
  alb -.-> cw
  ec2a & ec2b -.- iam
  asg -.->|"state ops"| s3
```

**Modules** map onto this as: `network` (VPC, subnets, IGW, NAT, flow logs),
`security` (the three SGs), `compute` (ALB, target group, launch template, ASG,
scaling policy, CW dashboard/alarm, instance IAM role), `database` (RDS, KMS,
Secrets Manager).

**Security chain** — each tier accepts traffic only from the tier in front of
it; no CIDRs in instance/DB ingress:

```mermaid
flowchart LR
  internet[Internet<br/>0.0.0.0/0] -->|":80"| albsg[alb-sg]
  albsg -->|"sg-ref :80"| instsg[instance-sg]
  instsg -->|"sg-ref :5432"| dbsg[db-sg]
```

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
