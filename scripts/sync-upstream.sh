#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR"

UPSTREAM_URL="git@github.com:Infisical/infisical.git"
DEFAULT_BRANCH="main"

usage() {
  echo "Usage: $0 {status|sync [--rebase] [--force-dirty]|push|ensure-remotes}"
  exit 1
}

ensure_remotes() {
  if ! git remote get-url upstream >/dev/null 2>&1; then
    git remote add upstream "$UPSTREAM_URL"
  fi
  git remote set-url --push upstream no_push
  git fetch upstream
  git remote -v
}

cmd="${1:-}"
shift || true

case "$cmd" in
  ensure-remotes)
    ensure_remotes
    ;;
  status)
    git status -sb
    git remote -v
    ;;
  sync)
    rebase=false
    force_dirty=false
    for arg in "$@"; do
      case "$arg" in
        --rebase) rebase=true ;;
        --force-dirty) force_dirty=true ;;
        *) usage ;;
      esac
    done
    if [ "$force_dirty" = false ] && [ -n "$(git status --porcelain)" ]; then
      echo "Working tree is dirty. Commit/stash changes or pass --force-dirty." >&2
      exit 1
    fi
    ensure_remotes
    if [ "$rebase" = true ]; then
      git rebase "upstream/${DEFAULT_BRANCH}"
    else
      git merge "upstream/${DEFAULT_BRANCH}"
    fi
    ;;
  push)
    git push origin "$DEFAULT_BRANCH"
    ;;
  *)
    usage
    ;;
esac
