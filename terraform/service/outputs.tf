output "ecs_service_name" {
  description = "Name of the deployed ECS service."
  value       = aws_ecs_service.service.name
}

output "task_definition_arn" {
  description = "ARN of the active task definition."
  value       = aws_ecs_task_definition.service.arn
}

output "target_group_arn" {
  description = "ARN of the environment target group."
  value       = aws_lb_target_group.service.arn
}

output "listener_rule_arn" {
  description = "ARN of the ALB listener rule serving this environment."
  value       = aws_lb_listener_rule.service.arn
}

output "log_group_name" {
  description = "CloudWatch log group receiving container logs."
  value       = aws_cloudwatch_log_group.service.name
}

output "service_url" {
  description = "HTTP URL of this environment through the shared ALB. Add TLS before production use."
  value       = "http://${var.alb_dns_name}${trimsuffix(var.path_pattern, "*")}"
}
