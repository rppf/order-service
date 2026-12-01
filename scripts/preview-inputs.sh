#!/usr/bin/env bash
#
# Derives the stable identifiers for a feature-branch preview environment and
# picks a free ALB listener-rule priority.
#
# Usage: preview-inputs.sh <branch> [service] [listener-arn] [base-priority]
#
# Prints shell-safe assignments (KEY=value) so callers can use:
#   eval "$(scripts/preview-inputs.sh "$BRANCH")"
#
set -euo pipefail

branch="${1:?usage: preview-inputs.sh <branch> [service] [listener-arn] [base-priority]}"
service="${2:-${SERVICE_NAME:-order-service}}"
listener_arn="${3:-${ALB_LISTENER_ARN:-}}"
base_priority="${4:-${PREVIEW_PRIORITY_BASE:-1000}}"

# `delete` events may deliver "refs/heads/feature/x" instead of "feature/x".
branch="${branch#refs/heads/}"

# Target-group names are capped at 32 characters, so keep the slug short and
# append a hash of the full branch name to avoid collisions between branches
# that slugify to the same prefix.
slug=$(printf '%s' "$branch" \
  | tr '[:upper:]' '[:lower:]' \
  | sed -E 's#^feature/##; s#[^a-z0-9]+#-#g; s#^-+##; s#-+$##' \
  | cut -c1-12)
[ -n "$slug" ] || slug="branch"

hash=$(printf '%s' "$branch" | sha256sum | cut -c1-6)
deployment_id="b-${slug}-${hash}"
path_pattern="/${deployment_id}/${service}/*"

# Keep previews in 1000..40999 so 1..999 stays reserved for persistent
# environments and there is headroom above the preview range.
candidate=$(( base_priority + (0x${hash} % 40000) ))
priority=$candidate

if [ -n "$listener_arn" ]; then
  p=$candidate
  for _ in $(seq 1 25); do
    holder=$(aws elbv2 describe-rules \
      --listener-arn "$listener_arn" \
      --output json 2>/dev/null \
      | jq -r --arg p "$p" '
          [ .Rules[]?
            | select(.Priority == $p)
            | .Conditions[]?
            | select(.Field == "path-pattern")
            | .Values[0] ] | first // empty')

    if [ -z "$holder" ] || [ "$holder" = "$path_pattern" ]; then
      priority=$p
      break
    fi
    p=$(( p + 1 ))
  done

  if [ "$priority" -gt 49000 ]; then
    echo "::error::Could not find a free ALB listener priority for ${branch}" >&2
    exit 1
  fi
fi

printf 'BRANCH=%q\n' "$branch"
printf 'DEPLOYMENT_ID=%q\n' "$deployment_id"
printf 'NAME_PREFIX=%q\n' "$deployment_id"
printf 'PATH_PATTERN=%q\n' "$path_pattern"
printf 'LISTENER_RULE_PRIORITY=%q\n' "$priority"
