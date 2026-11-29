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
  description = "Number of nodes in the replication group (1 primary + N-1 replicas)."
  type        = number
  default     = 2
}
