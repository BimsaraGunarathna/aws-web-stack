output "db_endpoint" {
  description = "Connection endpoint (host:port) for the database."
  value       = aws_db_instance.this.endpoint
}

output "db_address" {
  description = "Hostname of the database."
  value       = aws_db_instance.this.address
}

output "db_port" {
  description = "Port the database listens on."
  value       = aws_db_instance.this.port
}

output "db_name" {
  description = "Initial database name."
  value       = aws_db_instance.this.db_name
}

output "db_secret_arn" {
  description = "ARN of the Secrets Manager secret holding the DB master credentials."
  value       = aws_secretsmanager_secret.db.arn
}

output "db_kms_key_arn" {
  description = "ARN of the KMS key encrypting the DB password secret."
  value       = aws_kms_key.db.arn
}

# Test-support output exposing the underlying DB instance resource.
output "db_instance" {
  description = "RDS instance resource."
  value       = aws_db_instance.this
}
