variable "name" {
  description = "Name prefix for the ElastiCache resources."
  type        = string
  default     = "celery-broker"
}

variable "vpc_id" {
  description = "VPC where the replacement broker will live."
  type        = string
}

variable "subnet_ids" {
  description = "Subnet ids for the ElastiCache subnet group — private subnets, same VPC as the workers."
  type        = list(string)
}

variable "allowed_security_group_ids" {
  description = <<-EOT
    Security group ids allowed to reach the broker on the Redis/Valkey port.
    Scope this to the application/worker security group only — never 0.0.0.0/0
    for a broker holding task payloads.
  EOT
  type        = list(string)
}

variable "node_type" {
  description = "ElastiCache node type."
  type        = string
  default     = "cache.t4g.small"
}

variable "engine" {
  description = "ElastiCache engine. Valkey is the open-source fork AWS now recommends for new deployments."
  type        = string
  default     = "valkey"
}

variable "num_cache_clusters" {
  description = <<-EOT
    Number of nodes in the replication group (1 primary + N-1 replicas).
    Must be at least 2 — automatic failover and Multi-AZ are always
    enabled, and AWS requires 2+ nodes for both.
  EOT
  type        = number
  default     = 2

  validation {
    condition     = var.num_cache_clusters >= 2
    error_message = "num_cache_clusters must be at least 2 — automatic failover and Multi-AZ require it."
  }
}

variable "auth_token" {
  description = <<-EOT
    Redis AUTH token. Required for transit encryption to actually restrict
    access — without it, anyone who can reach the broker on the network can
    issue commands once the TLS handshake completes. Must be 16-128
    printable ASCII characters, excluding '/', '"' and '@'. Pass this via a
    secrets manager / CI secret, never a literal value in a .tfvars file
    committed to version control.
  EOT
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.auth_token) >= 16 && length(var.auth_token) <= 128
    error_message = "auth_token must be between 16 and 128 characters."
  }
}
