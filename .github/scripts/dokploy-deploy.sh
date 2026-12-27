#!/usr/bin/env bash
# Pushes a release's compose file and environment to a Dokploy compose project,
# then triggers a deployment.
#
# Usage: dokploy-deploy.sh <compose-file>
#
# Required environment:
#   DOKPLOY_URL, DOKPLOY_API_KEY, DOKPLOY_COMPOSE_ID
#   DEPLOY_ENV, RELEASE_VERSION, APP_DOMAIN
#   API_IMAGE, UI_IMAGE, MIGRATOR_IMAGE          (image@sha256 digests)
#   POSTGRES_DB, POSTGRES_USER, POSTGRES_PASSWORD
#   JWT_SECRET, JWT_ISSUER, JWT_AUDIENCE
# Optional: ASPNETCORE_ENVIRONMENT, JWT_EXPIRATION_MINUTES, BACKUP_KEEP
#
# Secrets are never printed, never passed as command-line arguments (visible
# in process listings), and only written to private temp files that are
# deleted on exit. Dokploy response bodies are not printed because they can
# echo the environment back.
set -euo pipefail

compose_file="${1:?usage: dokploy-deploy.sh <compose-file>}"
[[ -f "$compose_file" ]] || { echo "::error::Compose file not found: $compose_file"; exit 1; }

required=(DOKPLOY_URL DOKPLOY_API_KEY DOKPLOY_COMPOSE_ID
          DEPLOY_ENV RELEASE_VERSION APP_DOMAIN
          API_IMAGE UI_IMAGE MIGRATOR_IMAGE
          POSTGRES_DB POSTGRES_USER POSTGRES_PASSWORD
          JWT_SECRET JWT_ISSUER JWT_AUDIENCE)
optional=(ASPNETCORE_ENVIRONMENT JWT_EXPIRATION_MINUTES BACKUP_KEEP)
app_vars=(DEPLOY_ENV RELEASE_VERSION APP_DOMAIN
          API_IMAGE UI_IMAGE MIGRATOR_IMAGE
          POSTGRES_DB POSTGRES_USER POSTGRES_PASSWORD
          JWT_SECRET JWT_ISSUER JWT_AUDIENCE
          "${optional[@]}")

missing=()
for name in "${required[@]}"; do
  [[ -n "${!name:-}" ]] || missing+=("$name")
done
if (( ${#missing[@]} )); then
  echo "::error::Missing required configuration (GitHub Environment secrets/variables): ${missing[*]}"
  exit 1
fi
if [[ ! "$DOKPLOY_URL" =~ ^https://[^/]+$ ]]; then
  echo "::error::DOKPLOY_URL must be an HTTPS origin without a trailing path"
  exit 1
fi
digest_re='^ghcr\.io/[a-z0-9._-]+/daymark-(api|ui|migrator)@sha256:[a-f0-9]{64}$'
for name in API_IMAGE UI_IMAGE MIGRATOR_IMAGE; do
  [[ "${!name}" =~ $digest_re ]] || { echo "::error::$name must be an image@sha256 digest reference"; exit 1; }
done

umask 077
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Environment file for Docker Compose. Values are single-quoted so Compose
# does not interpolate characters such as '$' inside secrets.
env_file="$work/env"
: > "$env_file"
for name in "${app_vars[@]}"; do
  value="${!name:-}"
  [[ -n "$value" ]] || continue
  if [[ "$value" == *$'\n'* || "$value" == *"'"* ]]; then
    echo "::error::$name contains a newline or single quote, which is not supported"
    exit 1
  fi
  printf "%s='%s'\n" "$name" "$value" >> "$env_file"
done

printf 'x-api-key: %s\n' "$DOKPLOY_API_KEY" > "$work/headers"
printf 'Content-Type: application/json\n' >> "$work/headers"

jq -n \
  --arg composeId "$DOKPLOY_COMPOSE_ID" \
  --rawfile composeFile "$compose_file" \
  --rawfile env "$env_file" \
  '{composeId: $composeId, sourceType: "raw", composeFile: $composeFile, env: $env}' \
  > "$work/update.json"

jq -n \
  --arg composeId "$DOKPLOY_COMPOSE_ID" \
  --arg title "Deploy ${RELEASE_VERSION} to ${DEPLOY_ENV}" \
  --arg description "${GITHUB_SERVER_URL:-}/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID:-local}" \
  '{composeId: $composeId, title: $title, description: $description}' \
  > "$work/deploy.json"

api_post() { # <route> <body-file> <retries>
  local status
  status="$(curl --silent --show-error --output /dev/null --write-out '%{http_code}' \
    --retry "$3" --retry-all-errors --retry-delay 5 --max-time 60 \
    --header @"$work/headers" --data @"$2" \
    "${DOKPLOY_URL%/}/api/$1")" || { echo "::error::Dokploy $1 request failed"; return 1; }
  if [[ "$status" != 2* ]]; then
    echo "::error::Dokploy $1 returned HTTP $status"
    return 1
  fi
  echo "Dokploy $1: HTTP $status"
}

echo "Updating compose project for ${DEPLOY_ENV} (${RELEASE_VERSION})"
api_post compose.update "$work/update.json" 3

# No retries: a retried deploy request could queue a second deployment.
echo "Triggering deployment"
api_post compose.deploy "$work/deploy.json" 0
