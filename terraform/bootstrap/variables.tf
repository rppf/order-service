variable "aws_region" {
  description = "AWS region that hosts the platform, ECR repository and Terraform state."
  type        = string
}

variable "project_name" {
  description = "Short project identifier used in resource names and tags."
  type        = string
  default     = "order-service"
}

variable "github_owner" {
  description = "GitHub organisation or user that owns the repository."
  type        = string
  default     = "rppf"
}

variable "github_repository" {
  description = "GitHub repository name (without the owner)."
  type        = string
  default     = "order-service"
}

variable "github_owner_id" {
  description = "Numeric GitHub account ID for github_owner. Newer repositories receive OIDC subjects in the form repo:<owner>@<owner-id>/<repo>@<repo-id>:..."
  type        = string
  default     = "12427354"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_owner_id))
    error_message = "github_owner_id must be numeric."
  }
}

variable "github_repository_id" {
  description = "Numeric GitHub repository ID. Fetched with: gh api repos/<owner>/<repo> --jq .id"
  type        = string
  default     = "1478970228"

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "github_repository_id must be numeric."
  }
}

variable "persistent_branches" {
  description = "Branches allowed to deploy the persistent developer/staging/production environments."
  type        = list(string)
  default     = ["develop", "staging", "main"]
}

variable "feature_branch_pattern" {
  description = "Glob matching the branches that receive an ephemeral environment."
  type        = string
  default     = "feature/*"
}

variable "nonprod_environment_names" {
  description = "GitHub environment names used by non-production apply jobs."
  type        = list(string)
  default     = ["developer", "staging"]
}

variable "production_environment_name" {
  description = "GitHub environment name that gates production applies."
  type        = string
  default     = "production"
}

variable "state_bucket_name" {
  description = "Globally unique name of the S3 bucket that stores Terraform state."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.state_bucket_name))
    error_message = "state_bucket_name must be a valid S3 bucket name (3-63 chars, lowercase letters, digits, dots and hyphens)."
  }
}

variable "ecs_cluster_name" {
  description = "Name of the ECS cluster created by the platform stack."
  type        = string
  default     = "order-service-cluster"
}

variable "alb_name" {
  description = "Name of the shared Application Load Balancer created by the platform stack."
  type        = string
  default     = "order-service-alb"
}

variable "execution_role_name" {
  description = "Name of the ECS task execution role created by the platform stack."
  type        = string
  default     = "order-service-ecs-execution"
}

variable "ecr_repository_name" {
  description = "Existing ECR repository that receives the service images."
  type        = string
  default     = "sandbox/test-ecs-deployment"
}

variable "tags" {
  description = "Additional tags applied to every resource."
  type        = map(string)
  default     = {}
}
