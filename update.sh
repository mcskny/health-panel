#!/usr/bin/env bash
# Updates Health Panel in place: downloads the new version, tests or builds it, installs it, and rolls back if that fails.
#   ./update.sh          update whatever is installed on this machine (Mac app, server, or both)
#   ./update.sh --check  print how many new changes are waiting; change nothing
set -euo pipefail
export GIT_TERMINAL_PROMPT=0

install_all() {
  local found=0
  if [[ "$(uname)" == Darwin && -d "$HOME/Applications/Health Panel.app" ]]; then
    found=1; ./mac/install.sh || return 1
  fi
  if [[ -f server/install.env ]]; then
    found=1; ./server/install.sh || return 1
  fi
  [[ $found == 1 ]] || echo "Nothing is installed from this folder yet. Run mac/install.sh or server/install.sh first."
}

main() {
  cd "$(dirname "$0")"
  git fetch --quiet origin main
  local new old
  new=$(git rev-list --count HEAD..origin/main)
  if [[ "${1:-}" == --check ]]; then echo "$new"; return 0; fi
  if [[ $new == 0 ]]; then echo "Already up to date."; return 0; fi
  if [[ "$(git branch --show-current)" != main ]] || ! git diff --quiet HEAD; then
    echo "This folder has local changes or is not on the main branch. Commit or undo them, then try again."; return 1
  fi
  old=$(git rev-parse HEAD)
  echo "New changes:"; git log --format='  - %s' HEAD..origin/main
  git merge --ff-only --quiet origin/main || { echo "This folder has its own commits; update it by hand with git."; return 1; }
  if install_all; then echo "Updated."; return 0; fi
  echo "The new version did not install. Going back to the previous one."
  git reset --quiet --keep "$old"
  # The Mac app is replaced only after a successful build, so only the server may need its old files back.
  if [[ -f server/install.env ]]; then ./server/install.sh || true; fi
  return 1
}

# The whole script is read before it runs, so replacing this file during the update is safe.
main "$@"; exit
