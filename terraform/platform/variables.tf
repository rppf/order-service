variable "aws_region" {
  description = "Region for the shared platform."
  type        = string
}

variable "project_name" {
  description = "Short project identifier used in resource names and tags."
  type        = string
  default     = "order-service"
}

variable "cluster_name" {
  description = "Name of the shared ECS cluster."
  type        = string
  default     = "order-service-cluster"
}

variable "alb_name" {
  description = "Name of the shared Application Load Balancer."
  type        = string
  default     = "order-service-alb"
}

variable "execution_role_name" {
  description = "Name of the ECS task execution role."
  type        = string
  default     = "order-service-ecs-execution"
}

variable "vpc_cidr" {
  description = "CIDR block for the platform VPC."
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "availability_zone_count" {
  description = "Number of availability zones (and public subnets). An ALB needs at least two."
  type        = number
  default     = 2

  validation {
    condition     = var.availability_zone_count >= 2 && var.availability_zone_count <= 4
    error_message = "availability_zone_count must be between 2 and 4."
  }
}

variable "container_port" {
  description = "Port the service containers listen on."
  type        = number
  default     = 8080
}

variable "allowed_http_cidrs" {
  description = "CIDR blocks allowed to reach the ALB on port 80."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "ecr_repository_name" {
  description = "Existing ECR repository that receives the service images."
  type        = string
  default     = "sandbox/test-ecs-deployment"
}

variable "enable_container_insights" {
  description = "Enable CloudWatch Container Insights on the cluster (adds cost)."
  type        = bool
  default     = false
}

variable "alb_deletion_protection" {
  description = "Protect the shared ALB from accidental deletion."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Additional tags applied to every resource."
  type        = map(string)
  default     = {}
}
