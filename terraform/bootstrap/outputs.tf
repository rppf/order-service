output "state_bucket" {
  description = "S3 bucket backing the Terraform state of the platform and service stacks."
  value       = aws_s3_bucket.state.bucket
}

output "ci_nonprod_role_arn" {
  description = "GitHub Actions role for branch builds and non-production deployments (AWS_ROLE_ARN)."
  value       = aws_iam_role.ci_nonprod.arn
}

output "ci_prod_role_arn" {
  description = "GitHub Actions role for production deployments (AWS_ROLE_ARN_PROD)."
  value       = aws_iam_role.ci_prod.arn
}

output "github_oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider."
  value       = aws_iam_openid_connect_provider.github.arn
}
