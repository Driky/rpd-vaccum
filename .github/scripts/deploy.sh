#!/usr/bin/env bash
# Deploys the commit CI tested through Coolify's API and waits until it serves.
# Coolify always deploys the tip of main and cannot be given a commit, so the
# script checks that main points at that commit before, and reads which commit
# was deployed after.
set -euo pipefail

: "${COOLIFY_URL:?}" "${COOLIFY_TOKEN:?the COOLIFY_DEPLOY_TOKEN secret is missing}"
: "${APP_UUID:?}" "${HEALTH_URL:?}" "${HEAD_SHA:?}"
poll_seconds=${POLL_SECONDS:-5}
deploy_polls=${DEPLOY_POLLS:-300} # 25 minutes
health_polls=${HEALTH_POLLS:-36}  # 3 minutes

# Cloudflare, in front of Coolify, refuses some clients' default User-Agent.
coolify() {
  curl -sS --fail-with-body --max-time 30 -A rpd-vaccum-deploy \
    -H @<(printf 'Authorization: Bearer %s\n' "$COOLIFY_TOKEN") \
    -H 'Accept: application/json' "$@"
}

main_sha=$(git ls-remote origin refs/heads/main | cut -f1)
if [ -z "$main_sha" ]; then
  echo "::error::could not read the tip of main"
  exit 1
fi
if [ "$main_sha" != "$HEAD_SHA" ]; then
  echo "::warning::main moved on to $main_sha, whose own run deploys it"
  exit 0
fi

# Never retried: a second request could queue a second deploy.
answer=$(coolify -X POST "$COOLIFY_URL/api/v1/deploy?uuid=$APP_UUID")
deployment=$(jq -r '.deployments[0].deployment_uuid // empty' <<<"$answer")
if [ -z "$deployment" ]; then
  echo "::error::Coolify started no deployment: $(jq -r '.deployments[0].message // .message // "no reason given"' <<<"$answer")"
  exit 1
fi
echo "Coolify deployment $deployment started"

status=""
for ((i = 0; i < deploy_polls; i++)); do
  # The answer also holds the build log: print none of it but the status.
  if answer=$(coolify "$COOLIFY_URL/api/v1/deployments/$deployment"); then
    status=$(jq -r '.status // empty' <<<"$answer")
    case "$status" in
      finished) break ;;
      failed | cancelled-by-user | skipped)
        echo "::error::the deployment ended as $status, see its log in Coolify"
        exit 1
        ;;
    esac
  else
    echo "::warning::could not read the deployment, trying again"
  fi
  sleep "$poll_seconds"
done
if [ "$status" != finished ]; then
  echo "::error::the deployment did not finish in time (last status: ${status:-unknown})"
  exit 1
fi

# Coolify finishes a rolling update only once the new container passed its own
# health check. This checks the rest of the way: Traefik, HTTPS and the domain.
for ((i = 0; i < health_polls; i++)); do
  if curl -sS --fail --max-time 10 -A rpd-vaccum-deploy "$HEALTH_URL" | jq -e '.status == "ok"' >/dev/null; then
    deployed_sha=$(jq -r '.commit // empty' <<<"$answer")
    if [ "$deployed_sha" != "$HEAD_SHA" ]; then
      echo "::warning::Coolify deployed ${deployed_sha:-an unknown commit} instead of $HEAD_SHA"
    fi
    echo "Deployed and healthy"
    exit 0
  fi
  sleep "$poll_seconds"
done
echo "::error::the site does not answer on $HEALTH_URL"
exit 1
