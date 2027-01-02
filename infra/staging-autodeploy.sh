#!/bin/sh
# Poll the checked-out staging branch and redeploy when origin moves.
# Installed on coolploy only; production (R320) is untouched.
# Run by stagea-staging-autodeploy.timer or manually for a one-shot check.
set -eu
cd "$(dirname "$0")/.."

git_dir=$(git rev-parse --git-dir)
state="$git_dir/stagea-staging-last-deploy"
lock="$git_dir/stagea-staging-autodeploy.lock"

if command -v flock >/dev/null 2>&1; then
  exec 9>"$lock"
  flock -n 9 || { echo "staging autodeploy already running; skipping"; exit 0; }
fi

branch=$(git symbolic-ref --short -q HEAD || true)
if [ -z "$branch" ]; then
  echo "staging autodeploy: detached HEAD; checkout staging" >&2
  exit 1
fi
if [ -n "$(git status --porcelain)" ]; then
  echo "staging autodeploy: working tree is dirty; skipping" >&2
  exit 0
fi

git fetch -q origin "$branch"
remote=$(git rev-parse FETCH_HEAD)
head=$(git rev-parse HEAD)
deployed=$(cat "$state" 2>/dev/null || true)

if [ -z "$deployed" ]; then
  if [ "$head" = "$remote" ]; then
    echo "$head" > "$state"
    echo "staging autodeploy: initialized at $(git rev-parse --short HEAD)"
    exit 0
  fi
  deployed="$head"
fi

if [ "$deployed" = "$remote" ] && [ "$head" = "$remote" ]; then
  exit 0
fi

echo "staging autodeploy: $deployed -> $remote on $branch"
changed=$(git diff --name-only "$deployed" "$remote" || true)
build_shell=0
build_shop=0
if printf '%s\n' "$changed" | grep -qE '^shell/'; then build_shell=1; fi
if printf '%s\n' "$changed" | grep -qE '^(shop(/|$)|infra/shop\.Dockerfile$)'; then build_shop=1; fi

STAGEA_PULL=1 STAGEA_BUILD_SHELL="$build_shell" STAGEA_BUILD_SHOP="$build_shop" ./infra/deploy-staging.sh
newhead=$(git rev-parse HEAD)
if [ "$newhead" = "$remote" ]; then
  echo "$newhead" > "$state"
fi
echo "staging autodeploy: deployed $(git rev-parse --short HEAD) (shell=$build_shell shop=$build_shop)"
