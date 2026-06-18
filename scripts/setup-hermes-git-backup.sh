#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/hermes-git-common.sh
. "$SCRIPT_DIR/hermes-git-common.sh"
load_local_env "$SCRIPT_DIR"

usage() {
  cat <<'USAGE'
Usage:
  setup-hermes-git-backup.sh [git-remote]

Examples:
  ./scripts/setup-hermes-git-backup.sh git@github.com:YOU/hermes-home.git
  HERMES_GIT_REMOTE=git@github.com:YOU/hermes-home.git ./scripts/setup-hermes-git-backup.sh

The remote can be:
  git@github.com:YOU/hermes-home.git
  https://github.com/YOU/hermes-home.git
  YOU/hermes-home
USAGE
}

remote_arg="${1:-${HERMES_GIT_REMOTE:-}}"

if [ "${remote_arg:-}" = "-h" ] || [ "${remote_arg:-}" = "--help" ]; then
  usage
  exit 0
fi

[ -n "$remote_arg" ] || {
  usage >&2
  die "Set HERMES_GIT_REMOTE or pass the GitHub repo remote as the first argument."
}

remote="$(normalize_github_remote "$remote_arg")"

cleanup_all() {
  resume_hermes_gateway
  cleanup_git_askpass
}
trap cleanup_all EXIT

mkdir -p "$HERMES_HOME"
install_hermes_gitignore "$HERMES_HOME"

setup_git_askpass
check_remote_access "$remote"

if [ ! -d "$HERMES_HOME/.git" ]; then
  log "Initializing Git repo at $HERMES_HOME"
  git -C "$HERMES_HOME" init
else
  log "$HERMES_HOME is already a Git repo."
fi

git -C "$HERMES_HOME" checkout -B "$HERMES_BACKUP_BRANCH"

if git -C "$HERMES_HOME" remote get-url origin >/dev/null 2>&1; then
  git -C "$HERMES_HOME" remote set-url origin "$remote"
else
  git -C "$HERMES_HOME" remote add origin "$remote"
fi

pause_hermes_gateway
ensure_git_identity "$HERMES_HOME"
encrypt_sensitive_files "$HERMES_HOME"
untrack_plain_sensitive_files "$HERMES_HOME"

commit_all_if_needed "$HERMES_HOME" "Initial Hermes filesystem backup" || true

log "Pushing $HERMES_HOME to $remote"
git -C "$HERMES_HOME" push -u origin "$HERMES_BACKUP_BRANCH"

log "Done. ~/.hermes now points directly at the GitHub backup repo."
