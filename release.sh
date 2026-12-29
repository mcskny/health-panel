#!/usr/bin/env bash
# For the maintainer: tests, signs and publishes a release.   ./release.sh 1.1.0
# The signing key stays on this machine; its public half is in allowed_signers.
set -euo pipefail
cd "$(dirname "$0")"
KEY="${HEALTH_PANEL_SIGNING_KEY:-$HOME/.ssh/health_panel_release}"
[[ "${1:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: ./release.sh 1.2.3"; exit 1; }
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || { echo "Commit everything on main first."; exit 1; }
grep -qF "$(cut -d' ' -f1,2 "$KEY.pub")" allowed_signers || { echo "This key is not in allowed_signers."; exit 1; }
(cd server && python3 -m unittest -q)
[[ "$(uname)" != Darwin ]] || (cd mac && swift build -c release)
git -c gpg.format=ssh -c user.signingkey="$KEY" tag -s "v$1" -m "Health Panel $1"
git -c gpg.format=ssh -c gpg.ssh.allowedSignersFile=allowed_signers verify-tag "v$1"
git push --quiet --atomic origin main "v$1"
echo "Published v$1"
