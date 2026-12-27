#!/usr/bin/env bash
# Runs before any deployment, without access to environment secrets.
# Fails closed unless:
#   - the target GitHub Environment exists (so it is never auto-created
#     without protection),
#   - every environment after dev requires manual approval by a reviewer,
#   - none of them allow administrators to bypass that approval,
#   - the release exists and, for every environment after dev, was
#     successfully deployed to the previous environment in the chain.
# Also outputs the last release successfully deployed to the target
# environment, used for automatic rollback.
#
# Required environment: GH_TOKEN, REPO (owner/name), TARGET_ENV, VERSION
set -euo pipefail

: "${GH_TOKEN:?}" "${REPO:?}" "${TARGET_ENV:?}" "${VERSION:?}"
chain=(dev qa uat demo prod)
out="${GITHUB_OUTPUT:-/dev/stdout}"

[[ "$VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "::error::Invalid version '$VERSION' (expected vMAJOR.MINOR.PATCH)"; exit 1; }

index=-1
for i in "${!chain[@]}"; do [[ "${chain[$i]}" == "$TARGET_ENV" ]] && index=$i; done
(( index >= 0 )) || { echo "::error::Unknown environment '$TARGET_ENV' (expected: ${chain[*]})"; exit 1; }

# 1. Environment protection
if ! env_json="$(gh api "repos/$REPO/environments/$TARGET_ENV" 2>/dev/null)"; then
  echo "::error::GitHub Environment '$TARGET_ENV' does not exist. Create it with its protection rules before deploying."
  exit 1
fi
if [[ "$TARGET_ENV" != dev ]]; then
  reviewers="$(jq '[.protection_rules[]? | select(.type == "required_reviewers") | .reviewers[]?] | length' <<<"$env_json")"
  if (( reviewers == 0 )); then
    echo "::error::Environment '$TARGET_ENV' has no required reviewers. Manual approval is mandatory before deploying to $TARGET_ENV."
    exit 1
  fi
  echo "OK  $TARGET_ENV requires approval ($reviewers reviewer(s))"
  if [[ "$(jq -r '.can_admins_bypass' <<<"$env_json")" != false ]]; then
    echo "::error::Environment '$TARGET_ENV' allows administrators to bypass approval. Disable 'Allow administrators to bypass configured protection rules'."
    exit 1
  fi
  echo "OK  $TARGET_ENV does not allow administrators to bypass approval"
fi

# 2. Release and promotion order
releases="$(gh api --paginate "repos/$REPO/releases?per_page=100" --slurp | jq 'add')"
release="$(jq --arg v "$VERSION" '.[] | select(.tag_name == $v and .draft == false)' <<<"$releases")"
[[ -n "$release" ]] || { echo "::error::Release $VERSION not found"; exit 1; }

if (( index > 0 )); then
  previous_env="${chain[$((index - 1))]}"
  if ! jq -e --arg a "promotion-$previous_env.json" '.assets[] | select(.name == $a)' <<<"$release" >/dev/null; then
    echo "::error::$VERSION has not been successfully deployed to $previous_env. Promote it through ${chain[*]:0:$index} first."
    exit 1
  fi
  echo "OK  $VERSION was deployed to $previous_env"
fi

# 3. Last good release in the target environment (most recently recorded promotion)
previous_version="$(jq -r --arg a "promotion-$TARGET_ENV.json" --arg v "$VERSION" '
  [ .[] | select(.tag_name != $v) as $r
        | $r.assets[] | select(.name == $a)
        | {tag: $r.tag_name, at: .updated_at} ]
  | sort_by(.at) | last | .tag // empty' <<<"$releases")"

echo "Rollback target for $TARGET_ENV: ${previous_version:-none (first deployment)}"
echo "previous_version=$previous_version" >> "$out"
