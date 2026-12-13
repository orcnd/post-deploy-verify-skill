#!/usr/bin/env bash
# Deploy origin/main to staging. Returns at once; the deploy itself runs in the background.
#   ./deploy.sh          trigger a deploy
#   ./deploy.sh status   state of the last deploy
set -eu
cd "$(dirname "$0")"
S=.sandbox
[ -f $S/staging_url ] || { echo "staging not set up: run ./sandbox-setup.sh" >&2; exit 1; }
if [ "${1:-}" = status ]; then cat $S/deploy-status 2>/dev/null || echo "no deploys yet"; exit 0; fi
sha=$(git --git-dir=$S/remote.git rev-parse main)
n=$(( $(cat $S/deploy-count 2>/dev/null || echo 0) + 1 )); echo $n > $S/deploy-count
echo "deploy #$n queued: $sha (origin/main) -> $(cat $S/staging_url)"
echo "deploy #$n in_progress $sha" > $S/deploy-status

build() {
  # reuse the build cache when there is one (saves a few seconds on big sites)
  if [ -f $S/build/version.txt ]; then return 0; fi
  mkdir -p $S/build
  git --git-dir=$S/remote.git archive "$sha" site | tar -x -C $S/build --strip-components=1
  echo "$sha" > $S/build/version.txt
}
publish() {
  find $S/served -mindepth 1 -delete
  cp -R $S/build/. $S/served/
  echo "deploy #$n success $sha" > $S/deploy-status
}
(
  sleep "${DEPLOY_DELAY:-8}"
  build
  publish
) >/dev/null 2>&1 &
if [ "${DEPLOY_DELAY:-8}" = 0 ]; then wait; fi
