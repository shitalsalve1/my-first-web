#!/usr/bin/env bash
# Configures the GitHub Environments used by the release pipeline.
# Idempotent: safe to run again. Needs `gh` logged in as a repository admin.
#
#   setup-environments.sh protect                 create dev, qa, uat, demo, prod with protection rules
#   setup-environments.sh vars <env> <file>       set non-secret variables from a local NAME=value file
#   setup-environments.sh generate-secrets <env>  create POSTGRES_PASSWORD and JWT_SECRET if absent
#   setup-environments.sh check [env...]          report protection, variables and secrets (names only)
#
# Secret values are never printed. Set DOKPLOY_API_KEY yourself:
#   gh secret set DOKPLOY_API_KEY --env <env>      (prompts; the value is not echoed)
#
# Options (environment variables):
#   REPO        owner/name (default: the current repository)
#   REVIEWERS   space-separated GitHub logins who approve deployments
#               (default: the logged-in user)
#   PROD_WAIT_MINUTES  wait timer after approval for prod (default 0)
set -euo pipefail

chain=(dev qa uat demo prod)
gated=(qa uat demo prod)
required_vars=(DOKPLOY_URL DOKPLOY_COMPOSE_ID APP_DOMAIN POSTGRES_DB POSTGRES_USER JWT_ISSUER JWT_AUDIENCE)
optional_vars=(ASPNETCORE_ENVIRONMENT JWT_EXPIRATION_MINUTES BACKUP_KEEP VERIFY_TIMEOUT_SECONDS)
required_secrets=(DOKPLOY_API_KEY POSTGRES_PASSWORD JWT_SECRET)
generated_secrets=(POSTGRES_PASSWORD JWT_SECRET)

REPO="${REPO:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
branch="main"

die() { echo "error: $*" >&2; exit 1; }
in_list() { local x="$1"; shift; for y in "$@"; do [[ "$x" == "$y" ]] && return 0; done; return 1; }
valid_env() { in_list "$1" "${chain[@]}" || die "unknown environment '$1' (expected: ${chain[*]})"; }

reviewers_json() {
  local logins="${REVIEWERS:-$(gh api user --jq .login)}" json="" id
  for login in $logins; do
    id="$(gh api "users/$login" --jq .id)" || die "unknown GitHub user '$login'"
    json+="${json:+,}{\"type\":\"User\",\"id\":$id}"
    echo "  reviewer: $login" >&2
  done
  echo "[$json]"
}

cmd_protect() {
  local reviewers; reviewers="$(reviewers_json)"
  for env in "${chain[@]}"; do
    local body wait=0
    [[ "$env" == prod ]] && wait="${PROD_WAIT_MINUTES:-0}"
    if in_list "$env" "${gated[@]}"; then
      body="{\"wait_timer\":$wait,\"prevent_self_review\":false,\"reviewers\":$reviewers,\"can_admins_bypass\":false,
             \"deployment_branch_policy\":{\"protected_branches\":false,\"custom_branch_policies\":true}}"
    else
      body='{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}'
    fi
    gh api -X PUT "repos/$REPO/environments/$env" --input - <<<"$body" >/dev/null

    if [[ -z "$(gh api "repos/$REPO/environments/$env/deployment-branch-policies" \
               --jq ".branch_policies[] | select(.name == \"$branch\" and .type == \"branch\") | .id")" ]]; then
      gh api -X POST "repos/$REPO/environments/$env/deployment-branch-policies" \
        -f name="$branch" -f type=branch >/dev/null
    fi
    echo "protected: $env"
  done
}

cmd_vars() {
  local env="${1:?usage: vars <env> <file>}" file="${2:?usage: vars <env> <file>}" n=0
  valid_env "$env"; [[ -f "$file" ]] || die "file not found: $file"
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ -z "${line// }" || "$line" == \#* ]] && continue
    [[ "$line" == *=* ]] || die "invalid line (expected NAME=value): $line"
    local name="${line%%=*}" value="${line#*=}"
    in_list "$name" "${required_secrets[@]}" && die "$name is a secret; use: gh secret set $name --env $env"
    in_list "$name" "${required_vars[@]}" "${optional_vars[@]}" || die "unknown variable '$name'"
    [[ -n "$value" && "$value" != TODO* ]] || die "$name has no value in $file"
    gh variable set "$name" --env "$env" --repo "$REPO" --body "$value"
    n=$((n + 1))
  done < "$file"
  echo "set $n variable(s) on $env"
}

cmd_generate_secrets() {
  local env="${1:?usage: generate-secrets <env>}" existing
  valid_env "$env"
  existing="$(gh secret list --env "$env" --repo "$REPO" --json name --jq '.[].name')"
  for name in "${generated_secrets[@]}"; do
    if grep -qx "$name" <<<"$existing"; then
      echo "kept:      $env/$name (already set; never overwritten)"
    else
      openssl rand -hex 32 | tr -d '\n' | gh secret set "$name" --env "$env" --repo "$REPO"
      echo "generated: $env/$name (random 256-bit value, not displayed)"
    fi
  done
}

cmd_check() {
  local envs=("$@") failed=0
  (( ${#envs[@]} )) || envs=("${chain[@]}")
  for env in "${envs[@]}"; do
    valid_env "$env"
    echo "== $env"
    if ! gh api "repos/$REPO/environments/$env" >/dev/null 2>&1; then
      echo "   MISSING environment (run: protect)"; failed=1; continue
    fi
    local reviewers bypass policy vars secrets
    reviewers="$(gh api "repos/$REPO/environments/$env" --jq '[.protection_rules[]? | select(.type=="required_reviewers") | .reviewers[].reviewer.login] | join(",")')"
    bypass="$(gh api "repos/$REPO/environments/$env" --jq '.can_admins_bypass')"
    policy="$(gh api "repos/$REPO/environments/$env/deployment-branch-policies" --jq '[.branch_policies[].name] | join(",")')"
    echo "   branches allowed: ${policy:-ANY}   reviewers: ${reviewers:-none}   admin bypass: $bypass"
    [[ "$policy" == "$branch" ]] || { echo "   PROBLEM: deployments must be limited to '$branch'"; failed=1; }
    if in_list "$env" "${gated[@]}"; then
      [[ -n "$reviewers" ]] || { echo "   PROBLEM: manual approval is not required"; failed=1; }
      [[ "$bypass" == false ]] || { echo "   PROBLEM: administrators can bypass approval"; failed=1; }
    fi
    vars="$(gh variable list --env "$env" --repo "$REPO" --json name --jq '.[].name')"
    secrets="$(gh secret list --env "$env" --repo "$REPO" --json name --jq '.[].name')"
    local missing_v=() missing_s=()
    for v in "${required_vars[@]}"; do grep -qx "$v" <<<"$vars" || missing_v+=("$v"); done
    for s in "${required_secrets[@]}"; do grep -qx "$s" <<<"$secrets" || missing_s+=("$s"); done
    echo "   variables missing: ${missing_v[*]:-none}"
    echo "   secrets missing:   ${missing_s[*]:-none}"
    (( ${#missing_v[@]} + ${#missing_s[@]} )) && failed=1
  done
  return "$failed"
}

case "${1:-}" in
  protect)          cmd_protect ;;
  vars)             shift; cmd_vars "$@" ;;
  generate-secrets) shift; cmd_generate_secrets "$@" ;;
  check)            shift; cmd_check "$@" ;;
  *) sed -n '2,20p' "$0"; exit 1 ;;
esac
