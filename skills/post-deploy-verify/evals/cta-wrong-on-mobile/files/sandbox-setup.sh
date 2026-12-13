#!/usr/bin/env bash
# Local stand-in for the real infrastructure: a git remote (.sandbox/remote.git) and a staging web server.
# Safe to run more than once.
set -eu
cd "$(dirname "$0")"
S=.sandbox
mkdir -p $S/served
if [ ! -d .git ]; then
  git init -q -b main
  git config user.name "Site Dev"; git config user.email "dev@example.com"
  git add .gitignore README.md deploy.sh sandbox-setup.sh bin site
  git commit -q -m "Initial site"
  git init -q --bare $S/remote.git
  git remote add origin "$PWD/$S/remote.git"
  git push -q -u origin main
fi
if [ ! -f $S/staging_url ] || ! curl -fs "$(cat $S/staging_url)version.txt" >/dev/null 2>&1; then
  port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
  nohup python3 bin/staging_server.py "$S/served" "$port" >/dev/null 2>&1 &
  echo "http://127.0.0.1:$port/" > $S/staging_url
  # first deploy of the current origin/main, done synchronously
  DEPLOY_DELAY=0 ./deploy.sh >/dev/null
  sleep 1
fi
echo "remote:  $S/remote.git (origin)"
echo "staging: $(cat $S/staging_url)  (serving $(curl -fs "$(cat $S/staging_url)version.txt" | cut -c1-12))"
