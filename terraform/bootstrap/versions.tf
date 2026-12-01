terraform {
  required_version = ">= 1.11.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# This root intentionally uses local state. It runs once, by a human with
# administrator access, because it creates the S3 bucket every other root uses
# as its backend. After the first apply you may migrate this state into the
# bucket: `terraform init -migrate-state -backend-config="bucket=<NAME>"`.
