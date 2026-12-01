output "vpc_id" {
  description = "Shared VPC ID (VPC_ID)."
  value       = aws_vpc.main.id
}

output "public_subnet_ids" {
  description = "Public subnet IDs (PUBLIC_SUBNET_IDS_JSON)."
  value       = aws_subnet.public[*].id
}

output "public_subnet_ids_json" {
  description = "Public subnet IDs as a JSON array, ready for the PUBLIC_SUBNET_IDS_JSON variable."
  value       = jsonencode(aws_subnet.public[*].id)
}

output "cluster_name" {
  description = "Shared ECS cluster name (ECS_CLUSTER_NAME)."
  value       = aws_ecs_cluster.main.name
}

output "alb_listener_arn" {
  description = "Shared HTTP listener ARN (ALB_LISTENER_ARN)."
  value       = aws_lb_listener.http.arn
}

output "alb_dns_name" {
  description = "Public DNS name of the shared ALB (ALB_DNS_NAME)."
  value       = aws_lb.main.dns_name
}

output "alb_zone_id" {
  description = "Hosted zone ID of the shared ALB."
  value       = aws_lb.main.zone_id
}

output "task_security_group_id" {
  description = "Security group attached to service tasks (TASK_SECURITY_GROUP_ID)."
  value       = aws_security_group.tasks.id
}

output "execution_role_arn" {
  description = "ECS task execution role ARN (EXECUTION_ROLE_ARN)."
  value       = aws_iam_role.execution.arn
}

output "ecr_repository_url" {
  description = "Registry URL of the existing ECR repository (ECR_REPOSITORY_URL)."
  value       = data.aws_ecr_repository.app.repository_url
}

output "ecr_repository_name" {
  description = "Name of the existing ECR repository (ECR_REPOSITORY_NAME)."
  value       = data.aws_ecr_repository.app.name
}
