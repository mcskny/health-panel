#!/usr/bin/env bash
# Updates Health Panel in place to the newest signed release: checks the signature, tests or builds it, installs it,
# and rolls back if that fails.
#   ./update.sh          update whatever is installed on this machine (Mac app, server, or both)
#   ./update.sh --check  print how many new changes are waiting; change nothing
# A release must be signed with a key listed in allowed_signers. The list you already have decides, not the downloaded one,
# so someone who takes over the GitHub repository still cannot make this script run their code.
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

# Prints the commit of a release if it is really signed with a trusted key under this very name.
# ssh-keygen checks the signature directly: "git verify-tag" would also accept PGP and X.509 signatures from this computer's
# other keys. Everything refers to one fixed object id, so a tag that moves meanwhile makes no difference.
verified_commit() {
  local tag=$1 oid dir ok=1
  oid=$(git rev-parse --verify --quiet "refs/tags/$tag") || return 1
  [[ "$(git cat-file -t "$oid")" == tag ]] || return 1
  dir=$(mktemp -d)
  git cat-file tag "$oid" > "$dir/tag"
  sed '/^-----BEGIN SSH SIGNATURE-----$/,$d' "$dir/tag" > "$dir/text"
  sed -n '/^-----BEGIN SSH SIGNATURE-----$/,$p' "$dir/tag" > "$dir/sig"
  if git show HEAD:allowed_signers > "$dir/signers" 2>/dev/null \
    && [[ "$(sed -n '3s/^tag //p' "$dir/text")" == "$tag" ]] \
    && ssh-keygen -Y verify -f "$dir/signers" -I health-panel -n git -s "$dir/sig" < "$dir/text" > /dev/null 2>&1; then ok=0; fi
  rm -rf "$dir"
  [[ $ok == 0 ]] && git rev-parse --verify --quiet "$oid^{commit}"
}

main() {
  cd "$(dirname "$0")"
  local tag new old commit="" rejected=""
  git fetch --quiet --force --prune origin main '+refs/tags/v*:refs/tags/v*'
  # The newest release that is really signed wins; a planted tag is reported but cannot block later updates.
  for tag in $(git tag --list 'v[0-9]*' --sort=-version:refname); do
    if git merge-base --is-ancestor "refs/tags/$tag" HEAD 2>/dev/null; then continue; fi
    if commit=$(verified_commit "$tag"); then break; fi
    commit=""; rejected="$rejected $tag"
  done
  if [[ -n "$rejected" ]]; then echo "Ignored, not signed by a trusted key:$rejected" >&2; fi
  if [[ -z "$commit" ]]; then
    if [[ -n "$rejected" ]]; then return 1; fi
    if [[ "${1:-}" == --check ]]; then echo 0; else echo "Already up to date."; fi
    return 0
  fi
  new=$(git rev-list --count "HEAD..$commit")
  if [[ "${1:-}" == --check ]]; then echo "$new"; return 0; fi
  if [[ "$(git branch --show-current)" != main ]] || ! git diff --quiet HEAD; then
    echo "This folder has local changes or is not on the main branch. Commit or undo them, then try again."; return 1
  fi
  old=$(git rev-parse HEAD)
  echo "New in $tag:"; git log --format='  - %s' "HEAD..$commit"
  git merge --ff-only --quiet "$commit" || { echo "This folder has its own commits; update it by hand with git."; return 1; }
  if install_all; then echo "Updated to $tag."; return 0; fi
  echo "The new version did not install. Going back to the previous one."
  git reset --quiet --keep "$old"
  # The Mac app is replaced only after a successful build, so only the server may need its old files back.
  if [[ -f server/install.env ]]; then ./server/install.sh || true; fi
  return 1
}

# The whole script is read before it runs, so replacing this file during the update is safe.
main "$@"; exit
