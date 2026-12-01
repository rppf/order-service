#!/usr/bin/env bash
#
# Reaps ephemeral feature-branch environments.
#
# A preview is destroyed when:
#   * its branch no longer exists (merged and deleted), or
#   * STALE_AFTER_HOURS > 0 and the branch has no commits within that window.
#
# Set TARGET_BRANCH to destroy one environment unconditionally.
#
# Required environment: SERVICE_NAME, TF_STATE_BUCKET, AWS_REGION,
# GITHUB_REPOSITORY. Optional: GITHUB_TOKEN, ALB_LISTENER_ARN,
# STALE_AFTER_HOURS, TARGET_BRANCH, DRY_RUN.
#
set -euo pipefail

service="${SERVICE_NAME:?SERVICE_NAME is required}"
state_bucket="${TF_STATE_BUCKET:?TF_STATE_BUCKET is required}"
region="${AWS_REGION:?AWS_REGION is required}"
repo="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
target_branch="${TARGET_BRANCH:-}"
stale_after_hours="${STALE_AFTER_HOURS:-0}"
dry_run="${DRY_RUN:-false}"

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
service_dir="${script_dir}/../terraform/service"

destroy_preview() {
  local branch="$1" reason="$2"

  eval "$(bash "${script_dir}/preview-inputs.sh" "$branch" "$service" "${ALB_LISTENER_ARN:-}")"

  echo "::group::DESTROY ${branch} (${reason}) -> ${DEPLOYMENT_ID}"
  if [ "$dry_run" = "true" ]; then
    echo "dry run: would destroy ${service}/branches/${DEPLOYMENT_ID}.tfstate"
    echo "::endgroup::"
    return 0
  fi

  if [ -z "${TF_VAR_image_uri:-}" ]; then
    export TF_VAR_image_uri="${ECR_REPOSITORY_URL:-example.invalid/placeholder}:destroyed"
  fi

  export TF_VAR_environment="preview"
  export TF_VAR_deployment_id="$DEPLOYMENT_ID"
  export TF_VAR_name_prefix="$NAME_PREFIX"
  export TF_VAR_path_pattern="$PATH_PATTERN"
  export TF_VAR_listener_rule_priority="$LISTENER_RULE_PRIORITY"
  export TF_VAR_branch="$BRANCH"
  export TF_VAR_desired_count="${TF_VAR_desired_count:-1}"
  export TF_VAR_capacity_provider="${TF_VAR_capacity_provider:-FARGATE_SPOT}"

  terraform -chdir="$service_dir" init -input=false -reconfigure \
    -backend-config="bucket=${state_bucket}" \
    -backend-config="key=${service}/branches/${DEPLOYMENT_ID}.tfstate" \
    -backend-config="region=${region}" \
    -backend-config="encrypt=true" \
    -backend-config="use_lockfile=true" >/dev/null

  # Always review the destroy plan before applying it.
  terraform -chdir="$service_dir" plan -destroy -input=false -lock-timeout=10m -no-color -out=destroy.tfplan
  terraform -chdir="$service_dir" apply -input=false -lock-timeout=10m -no-color destroy.tfplan

  aws s3 rm "s3://${state_bucket}/${service}/branches/${DEPLOYMENT_ID}.tfstate" >/dev/null 2>&1 || true
  echo "::endgroup::"
}

branch_exists() {
  local branch="$1" token="${GITHUB_TOKEN:-}"

  # Without a token the safe default is "still exists" so nothing is removed.
  if [ -z "$token" ]; then
    return 0
  fi

  git ls-remote --exit-code --heads \
    "https://x-access-token:${token}@github.com/${repo}.git" \
    "refs/heads/${branch}" >/dev/null 2>&1
}

last_commit_epoch() {
  local branch="$1" encoded iso
  if [ -z "${GITHUB_TOKEN:-}" ]; then
    return 0
  fi

  encoded=$(jq -rn --arg b "$branch" '$b | @uri')
  iso=$(curl -fsS \
    -H "Authorization: Bearer ${GITHUB_TOKEN}" \
    -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/${repo}/commits?sha=${encoded}&per_page=1" \
    | jq -r '.[0].commit.committer.date // empty')

  if [ -n "$iso" ]; then
    date -d "$iso" +%s
  fi
}

if [ -n "$target_branch" ]; then
  destroy_preview "$target_branch" "manual request"
  exit 0
fi

mapfile -t service_arns < <(
  aws resourcegroupstaggingapi get-resources \
    --tag-filters '[{"Key":"Environment","Values":["preview"]},{"Key":"DeployedBy","Values":["github-actions"]}]' \
    --resource-type-filters ecs:service \
    --output json \
    | jq -r '.ResourceTagMappingList[]?.ResourceARN'
)

if [ "${#service_arns[@]}" -eq 0 ]; then
  echo "No preview services found."
  exit 0
fi

for arn in "${service_arns[@]}"; do
  tags=$(aws ecs list-tags-for-resource --resource-arn "$arn" --output json)
  branch=$(jq -r '.tags[]? | select(.key == "Branch") | .value' <<<"$tags" | head -n1)

  if [ -z "$branch" ]; then
    echo "skip ${arn##*/}: no Branch tag"
    continue
  fi

  if ! branch_exists "$branch"; then
    destroy_preview "$branch" "branch no longer exists"
    continue
  fi

  if [ "$stale_after_hours" -le 0 ]; then
    echo "keep ${branch}: branch still exists"
    continue
  fi

  epoch=$(last_commit_epoch "$branch" || true)
  if [ -z "${epoch:-}" ]; then
    echo "keep ${branch}: branch exists, last commit unknown"
    continue
  fi

  age_hours=$(( ( $(date +%s) - epoch ) / 3600 ))
  if [ "$age_hours" -ge "$stale_after_hours" ]; then
    destroy_preview "$branch" "stale for ${age_hours}h"
  else
    echo "keep ${branch}: last commit ${age_hours}h ago"
  fi
done
