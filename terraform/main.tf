resource "aws_elasticache_subnet_group" "broker" {
  name       = "${var.name}-subnet-group"
  subnet_ids = var.subnet_ids
}

resource "aws_security_group" "broker" {
  name_prefix = "${var.name}-"
  description = "Access to the Celery broker (ElastiCache). Scoped to application security groups only."
  vpc_id      = var.vpc_id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_security_group_rule" "broker_ingress" {
  for_each = toset(var.allowed_security_group_ids)

  type                     = "ingress"
  from_port                = 6379
  to_port                  = 6379
  protocol                 = "tcp"
  security_group_id        = aws_security_group.broker.id
  source_security_group_id = each.value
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

  automatic_failover_enabled = var.num_cache_clusters > 1
  multi_az_enabled           = var.num_cache_clusters > 1
  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
  # auth_token is required for transit encryption to actually gate access —
  # without it, anyone who can reach the broker on the network can talk to
  # it in the clear once the TLS handshake completes.
  auth_token = var.auth_token
}
