output "primary_endpoint" {
  description = "Primary endpoint address — becomes the new CELERY_BROKER_URL host once cut over."
  value       = aws_elasticache_replication_group.broker.primary_endpoint_address
}

output "reader_endpoint" {
  description = "Reader endpoint address, if the result backend benefits from read replicas."
  value       = aws_elasticache_replication_group.broker.reader_endpoint_address
}

output "kms_key_arn" {
  description = "ARN of the customer-managed key encrypting the broker at rest."
  value       = aws_kms_key.broker.arn
}
