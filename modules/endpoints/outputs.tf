output "secretsmanager_endpoint_id" {
  description = "ID of the Secrets Manager Interface VPC endpoint."
  value       = aws_vpc_endpoint.secretsmanager.id
}

output "kms_endpoint_id" {
  description = "ID of the KMS Interface VPC endpoint."
  value       = aws_vpc_endpoint.kms.id
}
