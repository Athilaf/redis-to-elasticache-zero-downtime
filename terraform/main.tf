data "aws_caller_identity" "current" {}

resource "aws_elasticache_subnet_group" "broker" {
  name       = "${var.name}-subnet-group"
  subnet_ids = var.subnet_ids
}

resource "aws_security_group" "broker" {
  name_prefix = "${var.name}-"
  description = "Access to the Celery broker (ElastiCache). Scoped to application security groups only."
  vpc_id      = var.vpc_id

  # No egress block: the broker never needs to call out anywhere, and
  # omitting it (rather than opening 0.0.0.0/0) denies all outbound by
  # default.
}

resource "aws_security_group_rule" "broker_ingress" {
  for_each = toset(var.allowed_security_group_ids)

  description              = "Broker port access from one allowed application security group."
  type                     = "ingress"
  from_port                = 6379
  to_port                  = 6379
  protocol                 = "tcp"
  security_group_id        = aws_security_group.broker.id
  source_security_group_id = each.value
}

# Customer-managed key so encryption at rest isn't gated behind the
# AWS-managed default key, whose access policy this project doesn't control.
resource "aws_kms_key" "broker" {
  description         = "CMK for Celery broker ElastiCache encryption at rest."
  enable_key_rotation = true

  # Explicit policy (account root only, no wildcard principal) rather than
  # relying on the implicit default key policy.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnableAccountRootFullAccess"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      }
    ]
  })
}

# A dedicated parameter group (rather than the default) so eviction policy
# and other broker-relevant settings are explicit and version-controlled,
# not whatever AWS's default happens to be this year.
resource "aws_elasticache_parameter_group" "broker" {
  name   = "${var.name}-params"
  family = "valkey7"

  parameter {
    name  = "maxmemory-policy"
    value = "noeviction" # a task queue must never silently drop a queued job to free memory
  }
}

resource "aws_elasticache_replication_group" "broker" {
  replication_group_id = var.name
  description          = "Celery broker — replacement for self-managed Redis"

  engine             = var.engine
  node_type          = var.node_type
  num_cache_clusters = var.num_cache_clusters

  subnet_group_name    = aws_elasticache_subnet_group.broker.name
  security_group_ids   = [aws_security_group.broker.id]
  parameter_group_name = aws_elasticache_parameter_group.broker.name

  # Literal `true`, not a var.num_cache_clusters-derived conditional:
  # Checkov's static analysis can't resolve a variable-dependent boolean,
  # and num_cache_clusters's own validation (variables.tf) requires >= 2
  # anyway — a "zero-downtime" broker has no single-node mode.
  automatic_failover_enabled = true
  multi_az_enabled           = true
  at_rest_encryption_enabled = true
  kms_key_id                 = aws_kms_key.broker.arn
  transit_encryption_enabled = true
  # auth_token is required for transit encryption to actually gate access —
  # without it, anyone who can reach the broker on the network can talk to
  # it in the clear once the TLS handshake completes.
  auth_token = var.auth_token
}
