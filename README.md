# Orders Service

Node.js service deployed to ECS Fargate through GitHub Actions and Terraform.

- Container listens on `8080`; `GET /health` is the ALB health check.
- Images are published to the existing ECR repository `sandbox/test-ecs-deployment`.
- One shared platform (VPC, ALB, ECS cluster) hosts every environment.
- `develop`, `staging` and `main` deploy persistent environments.
- Every `feature/*` branch gets an ephemeral environment with its own path on the shared ALB.

## Architecture

```
GitHub push
   |
   +--> test (npm test)
   |
   +--> build-image (reusable)
   |      buildx + GHA cache -> ECR :sha-<commit>
   |      digest output, Trivy scan, provenance + SBOM
   |
   +--> plan  -> tfplan artifact
   +--> apply -> environment gate -> ECS service update
                  |
                  +-- shared ALB listener rule -> target group -> Fargate task
```

| Environment | Branch          | Compute       | Tasks | Log retention | ALB priority |
| ----------- | --------------- | ------------- | ----- | ------------- | ------------ |
| `developer` | `develop`       | Fargate Spot  | 1     | 7 days        | 10           |
| `staging`   | `staging`       | Fargate       | 1     | 14 days       | 20           |
| `production`| `main`          | Fargate       | 2     | 30 days       | 30           |
| `preview`   | `feature/*`     | Fargate Spot  | 1     | 3 days        | 1000-40999   |

Preview URLs are path-based, for example:

```
http://<alb-dns-name>/b-login-fix-7a3b41/order-service/
```

The ALB forwards the full request path, so each environment receives a
`BASE_PATH` (`/<deployment-id>/order-service` or `/developer/order-service`) and
the service strips that prefix before routing. The target group health check
calls `/health` directly and is unaffected.

## Repository layout

```
terraform/
  bootstrap/   OIDC provider, CI roles, Terraform state bucket (local state, run once)
  platform/    VPC, subnets, ALB, ECS cluster, execution role, ECR lifecycle policy
  service/     One ECS service + target group + ALB rule per environment
.github/
  workflows/
    _build-image.yml        Reusable build: buildx, tags, scan, digest
    ci-cd.yml               Tests, build, plan/apply, preview deploy, destroy
    cleanup-previews.yml    Nightly reaper and manual destroy
  actions/
    subnet-ids/             Validates PUBLIC_SUBNET_IDS_JSON and exports TF_VAR_public_subnet_ids
  dependabot.yml
scripts/
  preview-inputs.sh         Derives preview IDs and a free ALB priority
  reap-previews.sh          Destroys previews whose branch is gone or stale
```

## Prerequisites

- Terraform `>= 1.11` locally.
- AWS credentials with administrator access for the one-time bootstrap.
- A GitHub repository with Actions enabled and the AWS account able to create an OIDC provider.

## Setup

### 1. Bootstrap (once, manually)

```bash
cd terraform/bootstrap
terraform init
terraform plan -var="aws_region=<REGION>" -var="state_bucket_name=<GLOBALLY_UNIQUE_BUCKET>" -out=tfplan
terraform apply tfplan
terraform output
```

This creates:

- the versioned, encrypted S3 bucket used for remote state,
- the GitHub Actions OIDC provider,
- `order-service-ci-nonprod` (branches, PRs, developer/staging environments),
- `order-service-ci-prod` (only the `production` environment).

The bootstrap root uses local state on purpose. After the first apply you may migrate it into the new bucket:

```bash
terraform init -migrate-state -backend-config="bucket=<BUCKET>" -backend-config="key=order-service/bootstrap/terraform.tfstate" -backend-config="region=<REGION>" -backend-config="encrypt=true" -backend-config="use_lockfile=true"
```

### 2. Platform

```bash
cd terraform/platform
terraform init \
  -backend-config="bucket=<BUCKET>" \
  -backend-config="key=order-service/platform/terraform.tfstate" \
  -backend-config="region=<REGION>" \
  -backend-config="encrypt=true" \
  -backend-config="use_lockfile=true"
terraform plan -var="aws_region=<REGION>" -var="ecr_repository_name=sandbox/test-ecs-deployment" -out=tfplan
terraform apply tfplan
terraform output
```

### 3. GitHub repository variables

Settings → Secrets and variables → Actions → Variables:

| Variable | Value |
| --- | --- |
| `AWS_REGION` | e.g. `ap-southeast-1` |
| `AWS_ROLE_ARN` | `ci_nonprod_role_arn` output |
| `AWS_ROLE_ARN_PROD` | `ci_prod_role_arn` output |
| `TF_STATE_BUCKET` | bootstrap bucket name |
| `SERVICE_NAME` | `order-service` |
| `ECR_REPOSITORY_NAME` | `sandbox/test-ecs-deployment` |
| `ECR_REPOSITORY_URL` | `<account>.dkr.ecr.<region>.amazonaws.com/sandbox/test-ecs-deployment` |
| `VPC_ID` | platform output `vpc_id` |
| `PUBLIC_SUBNET_IDS_JSON` | platform output `public_subnet_ids_json` (a JSON array, e.g. `["subnet-a","subnet-b"]`) |
| `ECS_CLUSTER_NAME` | platform output `cluster_name` |
| `ALB_LISTENER_ARN` | platform output `alb_listener_arn` |
| `ALB_DNS_NAME` | platform output `alb_dns_name` |
| `TASK_SECURITY_GROUP_ID` | platform output `task_security_group_id` |
| `EXECUTION_ROLE_ARN` | platform output `execution_role_arn` |

`PUBLIC_SUBNET_IDS_JSON` must be the raw JSON array. The `subnet-ids` composite action strips escaped quotes (a common terminal paste artifact) and rejects anything that is not an array of at least two subnet IDs before Terraform runs.

No static AWS credentials or secrets are stored in GitHub.

### 4. GitHub environments

Create `developer` and `staging` (no protection rules) and `production` (required reviewers) under Settings → Environments.

The OIDC trust policy expects these exact names: `developer` and `staging` map to the non-production role, `production` maps to the production role.

GitHub embeds numeric owner and repository IDs in the OIDC `sub` claim for newer repositories:

```
repo:<owner>@<owner-id>/<repo>@<repo-id>:ref:refs/heads/main
```

`github_owner_id` and `github_repository_id` in `terraform/bootstrap/variables.tf` must match the repository. Read them with:

```bash
gh api repos/rppf/order-service --jq '{owner: .owner.id, repo: .id}'
```

If they are wrong, every `configure-aws-credentials` step fails with `Not authorized to perform sts:AssumeRoleWithWebIdentity`.

## Branch workflow

| Action | Result |
| --- | --- |
| Push to `feature/<name>` | Build image, deploy a preview at `/<deployment-id>/order-service/` |
| Push to `develop` | Plan, then apply the `developer` environment |
| Push to `staging` | Plan, then apply the `staging` environment |
| Push to `main` | Plan, then apply `production` after reviewer approval |
| Delete a `feature/*` branch | Destroy that preview (plan-destroy first, then apply) |
| Nightly | Reap previews whose branch is gone, or idle for `STALE_AFTER_HOURS` (default 336) |

Open a PR to run unit tests plus `terraform fmt -check` and `terraform validate` for all three roots. PRs do not build or deploy.

### Images

- Every commit is tagged `sha-<full-sha>` and `br-<slug>-<short-sha>`.
- Deployments use the digest (`repo@sha256:...`), so a rollout is byte-for-byte reproducible.
- If `sha-<commit>` already exists, the build is skipped and the existing digest is reused. This keeps re-runs safe with an immutable repository.
- Builds publish an OCI index with SLSA provenance and an SBOM. ECS selects the `linux/amd64` manifest, and the deploy still pins the exact digest.
- Trivy reports `CRITICAL`/`HIGH` findings but does not block yet. Set `exit-code: "1"` in `_build-image.yml` once the baseline is clean.
- Third-party actions are pinned by commit SHA. First-party `actions/*` use major tags and Dependabot keeps both current.

## Cost notes

The platform is shared, so an idle preview costs roughly one 0.25 vCPU / 0.5 GB Fargate Spot task plus a few days of logs. The fixed costs are the ALB, the state bucket, and ECR storage. There is no NAT Gateway: tasks live in public subnets with public IPs, and the task security group only accepts traffic from the ALB.

`developer` and previews use `FARGATE_SPOT`; staging and production use `FARGATE`.

## Operations

**Preview cleanup manually**

Actions → `cleanup-previews` → Run workflow → set `branch` to a feature branch.

**Rollback**

- Runtime: the ECS deployment circuit breaker rolls back a failed rollout automatically. Re-deploy a previous digest to roll forward.
- Infrastructure: previews and environments are destroyed with a reviewed `plan -destroy` artifact, never a blind destroy.

**OIDC assume-role failures**

CloudTrail stores the rejected subject in `userIdentity.principalId` of the `AssumeRoleWithWebIdentity` event. Compare it with `local.github_subject_prefix` in `terraform/bootstrap/main.tf`; if the repository IDs differ, update the bootstrap variables and re-apply.

**`couldn't find resource` for a resource that exists**

The AWS provider maps any HTTP 400 from some read calls (for example `ecs:DescribeTaskDefinition`) to "not found" and drops the AWS error message, so a missing IAM permission looks like a missing resource. If Terraform says a resource it just created "couldn't find resource", check CloudTrail for the CI role:

```bash
aws cloudtrail lookup-events \
  --lookup-attributes AttributeKey=Username,AttributeValue=GitHubActions \
  --start-time 2026-01-01T00:00:00Z --end-time 2026-01-01T01:00:00Z \
  --query 'Events[].CloudTrailEvent' --output text | grep -o '"eventName":"[^"]*","awsRegion":"[^"]*"[^}]*"errorCode":"[^"]*"' 
```

Some ECS actions (`DescribeTaskDefinition`, `DeregisterTaskDefinition`, the `List*` APIs) support no resource types, so they must be granted with `"Resource": "*"`. Scoping them to an ARN makes IAM ignore the statement. Verify a grant with:

```bash
aws iam simulate-principal-policy \
  --policy-source-arn arn:aws:iam::<account>:role/order-service-ci-prod \
  --action-names ecs:DescribeTaskDefinition \
  --resource-arns "*" \
  --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output text
```

**Local validation**

```bash
npm test
terraform fmt -check -recursive terraform
for root in terraform/bootstrap terraform/platform terraform/service; do
  terraform -chdir="$root" init -backend=false
  terraform -chdir="$root" validate
done
```

## Known trade-offs

- All environments share one cluster and ALB. Network isolation between previews is not provided; the shared task security group only allows ALB ingress.
- The ECS task execution role uses the standard `ecs-tasks.amazonaws.com` trust policy. AWS does not populate `aws:SourceArn`/`aws:SourceAccount` for that assume-role call, so confused-deputy conditions are not applied there; the role is only passable through the scoped `iam:PassRole` grant in the CI policy.
- TLS is not configured. Add an ACM certificate, an HTTPS listener, and a redirect before production traffic.
