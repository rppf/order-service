provider "aws" {
  region = var.aws_region

  default_tags {
    tags = local.common_tags
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id

  common_tags = merge(var.tags, {
    Project   = var.project_name
    ManagedBy = "terraform"
    Stack     = "bootstrap"
  })

  ecr_repository_arn = "arn:aws:ecr:${var.aws_region}:${local.account_id}:repository/${var.ecr_repository_name}"
  cluster_arn        = "arn:aws:ecs:${var.aws_region}:${local.account_id}:cluster/${var.ecs_cluster_name}"
  service_arns       = ["arn:aws:ecs:${var.aws_region}:${local.account_id}:service/${var.ecs_cluster_name}/*"]
  task_arns          = ["arn:aws:ecs:${var.aws_region}:${local.account_id}:task/${var.ecs_cluster_name}/*"]
  listener_arn       = "arn:aws:elasticloadbalancing:${var.aws_region}:${local.account_id}:listener/app/${var.alb_name}/*"
  listener_rule_arn  = "arn:aws:elasticloadbalancing:${var.aws_region}:${local.account_id}:listener-rule/app/${var.alb_name}/*"
  target_group_arns  = ["arn:aws:elasticloadbalancing:${var.aws_region}:${local.account_id}:targetgroup/*"]

  # Persistent environments register task definitions as "<service>-<env>";
  # feature branches register them as "b-<slug>-<hash>".
  task_definition_arns = [
    "arn:aws:ecs:${var.aws_region}:${local.account_id}:task-definition/${var.project_name}-*",
    "arn:aws:ecs:${var.aws_region}:${local.account_id}:task-definition/b-*",
  ]

  log_group_arns = [
    "arn:aws:logs:${var.aws_region}:${local.account_id}:log-group:/ecs/${var.project_name}/*",
  ]

  execution_role_arn = "arn:aws:iam::${local.account_id}:role/${var.execution_role_name}"

  # Newer GitHub repositories receive OIDC subjects that embed the numeric
  # owner and repository IDs, for example:
  #   repo:rppf@12427354/order-service@1478970228:ref:refs/heads/main
  # The legacy "repo:<owner>/<repo>" form does not match those tokens.
  github_subject_prefix = "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repository}@${var.github_repository_id}"

  repository_subjects = concat(
    [
      for branch in var.persistent_branches :
      "${local.github_subject_prefix}:ref:refs/heads/${branch}"
    ],
    [
      for environment in var.nonprod_environment_names :
      "${local.github_subject_prefix}:environment:${environment}"
    ],
    [
      "${local.github_subject_prefix}:ref:refs/heads/${var.feature_branch_pattern}",
    ]
  )
}

# ---------------------------------------------------------------------------
# Terraform state bucket
# ---------------------------------------------------------------------------

resource "aws_s3_bucket" "state" {
  bucket        = var.state_bucket_name
  force_destroy = false
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "abort-incomplete-multipart-uploads"
    status = "Enabled"
    filter {}

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"
    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

data "aws_iam_policy_document" "state_bucket" {
  statement {
    sid    = "DenyInsecureTransport"
    effect = "Deny"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.state.arn,
      "${aws_s3_bucket.state.arn}/*",
    ]

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.state_bucket.json
}

# ---------------------------------------------------------------------------
# GitHub Actions OIDC
# ---------------------------------------------------------------------------

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "github_nonprod_trust" {
  statement {
    sid     = "GitHubActionsNonProd"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = local.repository_subjects
    }
  }
}

data "aws_iam_policy_document" "github_prod_trust" {
  statement {
    sid     = "GitHubActionsProduction"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${local.github_subject_prefix}:environment:${var.production_environment_name}"]
    }
  }
}

# ---------------------------------------------------------------------------
# CI permissions
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "ci_deploy" {
  statement {
    sid       = "EcrLogin"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "EcrPushPull"
    effect = "Allow"

    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchDeleteImage",
      "ecr:BatchGetImage",
      "ecr:CompleteLayerUpload",
      "ecr:DescribeImages",
      "ecr:DescribeRepositories",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:ListImages",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]

    resources = [local.ecr_repository_arn]
  }

  statement {
    sid    = "TerraformStateBucket"
    effect = "Allow"

    actions = [
      "s3:GetBucketLocation",
      "s3:GetBucketVersioning",
      "s3:ListBucket",
    ]

    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid       = "TerraformStateObjects"
    effect    = "Allow"
    actions   = ["s3:DeleteObject", "s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.state.arn}/*"]
  }

  statement {
    sid       = "EcsClusterRead"
    effect    = "Allow"
    actions   = ["ecs:DescribeClusters"]
    resources = [local.cluster_arn]
  }

  # The ECS list APIs are account-wide: they support no resource types, so IAM
  # evaluates them against "*" and a statement scoped to a cluster ARN never
  # matches.
  statement {
    sid       = "EcsListRead"
    effect    = "Allow"
    actions   = ["ecs:ListClusters", "ecs:ListServices", "ecs:ListTasks"]
    resources = ["*"]
  }

  statement {
    sid    = "EcsServiceLifecycle"
    effect = "Allow"

    actions = [
      "ecs:CreateService",
      "ecs:DeleteService",
      "ecs:DescribeServices",
      "ecs:UpdateService",
    ]

    resources = local.service_arns
  }

  statement {
    sid       = "EcsTaskRead"
    effect    = "Allow"
    actions   = ["ecs:DescribeTasks"]
    resources = local.task_arns
  }

  statement {
    sid       = "EcsTaskDefinitionRegister"
    effect    = "Allow"
    actions   = ["ecs:RegisterTaskDefinition"]
    resources = local.task_definition_arns
  }

  # DescribeTaskDefinition and DeregisterTaskDefinition support no resource
  # types, so scoping them to task-definition ARNs makes IAM ignore the
  # statement entirely. The AWS provider treats the resulting AccessDenied
  # (an HTTP 400) as "not found" and reports the misleading
  # "reading ECS Task Definition (...): couldn't find resource".
  statement {
    sid       = "EcsTaskDefinitionReadDeregister"
    effect    = "Allow"
    actions   = ["ecs:DeregisterTaskDefinition", "ecs:DescribeTaskDefinition"]
    resources = ["*"]
  }

  statement {
    sid    = "EcsTagging"
    effect = "Allow"

    actions = [
      "ecs:ListTagsForResource",
      "ecs:TagResource",
      "ecs:UntagResource",
    ]

    resources = concat(
      [local.cluster_arn],
      local.service_arns,
      local.task_arns,
      local.task_definition_arns,
    )
  }

  statement {
    sid       = "ResourceTagDiscovery"
    effect    = "Allow"
    actions   = ["tag:GetResources"]
    resources = ["*"]
  }

  statement {
    sid       = "ElbDescribe"
    effect    = "Allow"
    actions   = ["elasticloadbalancing:Describe*"]
    resources = ["*"]
  }

  statement {
    sid       = "ElbListenerRuleCreate"
    effect    = "Allow"
    actions   = ["elasticloadbalancing:CreateRule"]
    resources = [local.listener_arn]
  }

  statement {
    sid       = "ElbListenerRuleManage"
    effect    = "Allow"
    actions   = ["elasticloadbalancing:DeleteRule", "elasticloadbalancing:ModifyRule"]
    resources = [local.listener_rule_arn]
  }

  statement {
    sid    = "ElbTargetGroups"
    effect = "Allow"

    actions = [
      "elasticloadbalancing:CreateTargetGroup",
      "elasticloadbalancing:DeleteTargetGroup",
      "elasticloadbalancing:ModifyTargetGroup",
      "elasticloadbalancing:ModifyTargetGroupAttributes",
    ]

    resources = local.target_group_arns
  }

  statement {
    sid    = "ElbTagging"
    effect = "Allow"

    actions = [
      "elasticloadbalancing:AddTags",
      "elasticloadbalancing:RemoveTags",
    ]

    resources = concat([local.listener_arn, local.listener_rule_arn], local.target_group_arns)
  }

  statement {
    sid       = "CloudWatchLogsRead"
    effect    = "Allow"
    actions   = ["logs:DescribeLogGroups", "logs:ListTagsForResource"]
    resources = ["*"]
  }

  statement {
    sid    = "CloudWatchLogsMutate"
    effect = "Allow"

    actions = [
      "logs:CreateLogGroup",
      "logs:DeleteLogGroup",
      "logs:PutRetentionPolicy",
      "logs:TagResource",
      "logs:UntagResource",
    ]

    resources = local.log_group_arns
  }

  statement {
    sid       = "PassEcsExecutionRole"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = [local.execution_role_arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }

  statement {
    sid    = "ReadOnlyLookupsForProvider"
    effect = "Allow"

    actions = [
      "ec2:DescribeAvailabilityZones",
      "ec2:DescribeInternetGateways",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeSubnets",
      "ec2:DescribeTags",
      "ec2:DescribeVpcs",
    ]

    resources = ["*"]
  }

  statement {
    sid       = "CallerIdentity"
    effect    = "Allow"
    actions   = ["sts:GetCallerIdentity"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "ci_deploy" {
  name        = "${var.project_name}-ci-deploy"
  description = "Permissions used by GitHub Actions to build images and deploy the ${var.project_name} ECS service."
  policy      = data.aws_iam_policy_document.ci_deploy.json
}

resource "aws_iam_role" "ci_nonprod" {
  name                 = "${var.project_name}-ci-nonprod"
  description          = "GitHub Actions role for branch builds and non-production deployments."
  assume_role_policy   = data.aws_iam_policy_document.github_nonprod_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role" "ci_prod" {
  name                 = "${var.project_name}-ci-prod"
  description          = "GitHub Actions role for production deployments, gated by the GitHub production environment."
  assume_role_policy   = data.aws_iam_policy_document.github_prod_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "ci_nonprod" {
  role       = aws_iam_role.ci_nonprod.name
  policy_arn = aws_iam_policy.ci_deploy.arn
}

resource "aws_iam_role_policy_attachment" "ci_prod" {
  role       = aws_iam_role.ci_prod.name
  policy_arn = aws_iam_policy.ci_deploy.arn
}
