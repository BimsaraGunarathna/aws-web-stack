variable "project_name" {
  description = "Name prefix for endpoint resources."
  type        = string
}

variable "vpc_id" {
  description = "VPC where the Interface endpoints are created."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets the endpoint ENIs are attached to (one per AZ)."
  type        = list(string)
}

variable "endpoint_sg_id" {
  description = "Security group attached to the endpoint ENIs. Should allow 443 from the app instance SG only."
  type        = string
}

variable "db_secret_arn" {
  description = "ARN of the Secrets Manager secret the endpoint policy will scope GetSecretValue to."
  type        = string
}

variable "db_kms_key_arn" {
  description = "ARN of the KMS key the endpoint policy will scope Decrypt to."
  type        = string
}

variable "tags" {
  description = "Common tags."
  type        = map(string)
  default     = {}
}
