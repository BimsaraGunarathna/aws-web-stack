# Interface VPC endpoints for credential retrieval. Keep Secrets Manager and
# KMS traffic on the AWS backbone — instances never need to traverse the NAT
# gateway to fetch DB credentials.
#
# Endpoint resource policies scope the allowed actions to the specific
# secret/key ARNs, so even a misconfigured caller in the same VPC cannot use
# these endpoints to reach unrelated secrets or keys.

data "aws_region" "current" {}

resource "aws_vpc_endpoint" "secretsmanager" {
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.private_subnet_ids
  security_group_ids  = [var.endpoint_sg_id]
  private_dns_enabled = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = "secretsmanager:GetSecretValue"
      Resource  = var.db_secret_arn
    }]
  })

  tags = merge(var.tags, { Name = "${var.project_name}-secretsmanager-endpoint" })
}

resource "aws_vpc_endpoint" "kms" {
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.kms"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = var.private_subnet_ids
  security_group_ids  = [var.endpoint_sg_id]
  private_dns_enabled = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = "*"
      Action    = "kms:Decrypt"
      Resource  = var.db_kms_key_arn
    }]
  })

  tags = merge(var.tags, { Name = "${var.project_name}-kms-endpoint" })
}
