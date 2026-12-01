variable "aws_region" {
  description = "Region of the shared platform."
  type        = string
}

variable "service_name" {
  description = "Service identifier used for the container name and log groups."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.service_name))
    error_message = "service_name must contain lowercase letters, digits, and hyphens only."
  }
}

variable "name_prefix" {
  description = "Stable prefix for the target group, ECS service and task definition family. Must be 32 characters or fewer."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]{0,30}[a-z0-9])?$", var.name_prefix))
    error_message = "name_prefix must be 1-32 lowercase letters, digits or hyphens, and cannot start or end with a hyphen."
  }
}

variable "environment" {
  description = "Logical environment: developer, staging, production or preview."
  type        = string
}

variable "deployment_id" {
  description = "Unique suffix for this deployment, for example developer or b-login-fix-a1b2c3."
  type        = string
}

variable "branch" {
  description = "Git branch that owns this environment. Empty for persistent environments."
  type        = string
  default     = ""
}

variable "image_uri" {
  description = "Image reference, ideally pinned by digest (repo@sha256:...)."
  type        = string
}

variable "cluster_name" {
  description = "Name of the shared ECS cluster."
  type        = string
}

variable "vpc_id" {
  description = "VPC of the shared platform."
  type        = string
}

variable "public_subnet_ids" {
  description = "Public subnets the tasks are placed in."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "Provide at least two public subnet IDs."
  }
}

variable "task_security_group_id" {
  description = "Security group that only accepts traffic from the shared ALB."
  type        = string
}

variable "execution_role_arn" {
  description = "ECS task execution role ARN."
  type        = string
}

variable "listener_arn" {
  description = "ARN of the shared ALB HTTP listener."
  type        = string
}

variable "listener_rule_priority" {
  description = "Priority of this environment's ALB listener rule."
  type        = number

  validation {
    condition     = var.listener_rule_priority >= 1 && var.listener_rule_priority <= 50000
    error_message = "ALB listener rule priority must be between 1 and 50000."
  }
}

variable "path_pattern" {
  description = "Path pattern routed to this environment, for example /developer/order-service/*."
  type        = string

  validation {
    condition     = startswith(var.path_pattern, "/")
    error_message = "path_pattern must start with a slash."
  }
}

variable "alb_dns_name" {
  description = "Public DNS name of the shared ALB, used to build the service URL."
  type        = string
}

variable "container_port" {
  description = "Port the container listens on."
  type        = number
  default     = 8080
}

variable "health_check_path" {
  description = "HTTP path used by the target group health check."
  type        = string
  default     = "/health"
}

variable "cpu" {
  description = "Fargate task CPU units."
  type        = number
  default     = 256
}

variable "memory" {
  description = "Fargate task memory in MiB."
  type        = number
  default     = 512
}

variable "desired_count" {
  description = "Number of running tasks."
  type        = number
  default     = 1
}

variable "capacity_provider" {
  description = "Fargate capacity provider. Use FARGATE_SPOT for ephemeral environments."
  type        = string
  default     = "FARGATE"

  validation {
    condition     = contains(["FARGATE", "FARGATE_SPOT"], var.capacity_provider)
    error_message = "capacity_provider must be FARGATE or FARGATE_SPOT."
  }
}

variable "cpu_architecture" {
  description = "Task CPU architecture."
  type        = string
  default     = "X86_64"

  validation {
    condition     = contains(["X86_64", "ARM64"], var.cpu_architecture)
    error_message = "cpu_architecture must be X86_64 or ARM64."
  }
}

variable "assign_public_ip" {
  description = "Assign a public IP so tasks can reach ECR without a NAT gateway."
  type        = bool
  default     = true
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention for this environment."
  type        = number
  default     = 7
}

variable "deregistration_delay" {
  description = "Seconds to wait before deregistering a task from the target group."
  type        = number
  default     = 20
}

variable "tags" {
  description = "Additional tags applied to every resource."
  type        = map(string)
  default     = {}
}
