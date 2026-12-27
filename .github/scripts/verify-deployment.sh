#!/usr/bin/env bash
# Verifies a deployment through the public URL, independently of Dokploy:
#   1. /api/version reports the expected commit (the new image is serving)
#   2. /api/health/ready succeeds 3 times in a row (database reachable)
#   3. The UI (/health and /) responds through Nginx
#
# Required environment: APP_URL, EXPECTED_COMMIT
# Optional: VERIFY_TIMEOUT_SECONDS (default 600), VERIFY_INTERVAL_SECONDS (default 10)
set -euo pipefail

: "${APP_URL:?APP_URL is required}"
: "${EXPECTED_COMMIT:?EXPECTED_COMMIT is required}"
timeout="${VERIFY_TIMEOUT_SECONDS:-600}"
interval="${VERIFY_INTERVAL_SECONDS:-10}"
base="${APP_URL%/}"
deadline=$(( SECONDS + timeout ))

get() { curl --silent --show-error --max-time 10 "$@" 2>/dev/null; }

echo "Waiting for ${base} to serve commit ${EXPECTED_COMMIT:0:12} (timeout ${timeout}s)"
while :; do
  commit="$(get "${base}/api/version" | jq -r '.commit // empty' 2>/dev/null || true)"
  if [[ "$commit" == "$EXPECTED_COMMIT" ]]; then
    echo "OK  /api/version reports ${commit:0:12}"
    break
  fi
  if (( SECONDS >= deadline )); then
    echo "::error::Timed out: ${base}/api/version reports '${commit:-no response}', expected ${EXPECTED_COMMIT}"
    exit 1
  fi
  echo "..  serving '${commit:-no response}', waiting ${interval}s"
  sleep "$interval"
done

passes=0
while (( passes < 3 )); do
  if [[ "$(get -o /dev/null -w '%{http_code}' "${base}/api/health/ready")" == 200 ]]; then
    passes=$(( passes + 1 ))
  else
    passes=0
    if (( SECONDS >= deadline )); then
      echo "::error::Timed out: ${base}/api/health/ready is not healthy"
      exit 1
    fi
  fi
  sleep 2
done
echo "OK  /api/health/ready healthy 3 times in a row"

for path in /health /; do
  status="$(get -o /dev/null -w '%{http_code}' "${base}${path}")"
  if [[ "$status" != 200 ]]; then
    echo "::error::${base}${path} returned HTTP ${status}"
    exit 1
  fi
  echo "OK  UI ${path} HTTP 200"
done

echo "Deployment verified."
