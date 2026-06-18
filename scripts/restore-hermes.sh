#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/hermes-git-common.sh
. "$SCRIPT_DIR/hermes-git-common.sh"
load_local_env "$SCRIPT_DIR"

force=0
remote_arg="${HERMES_GIT_REMOTE:-}"

usage() {
  cat <<'USAGE'
Usage:
  restore-hermes.sh [--force] [git-remote]

Examples:
  ./scripts/restore-hermes.sh git@github.com:YOU/hermes-home.git
  ./scripts/restore-hermes.sh --force

If ~/.hermes already exists and is not empty, --force moves it aside before cloning.
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --force)
      force=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      remote_arg="$1"
      ;;
  esac
  shift
done

[ -n "$remote_arg" ] || {
  usage >&2
  die "Set HERMES_GIT_REMOTE or pass the GitHub repo remote as an argument."
}

remote="$(normalize_github_remote "$remote_arg")"

cleanup_all() {
  resume_hermes_gateway
  cleanup_git_askpass
}
trap cleanup_all EXIT

setup_git_askpass
check_remote_access "$remote"
pause_hermes_gateway

if [ -d "$HERMES_HOME/.git" ]; then
  log "$HERMES_HOME is already a Git repo. Pulling latest backup instead of cloning."
  git -C "$HERMES_HOME" pull --ff-only origin "$HERMES_BACKUP_BRANCH"
  decrypt_sensitive_files "$HERMES_HOME"
  log "Restore pull complete."
  exit 0
fi

if [ -e "$HERMES_HOME" ] && [ -n "$(find "$HERMES_HOME" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]; then
  if [ "$force" != "1" ]; then
    die "$HERMES_HOME exists and is not empty. Re-run with --force to move it aside and restore."
  fi

  backup_path="$HERMES_HOME.before-restore.$(timestamp_utc)"
  log "Moving existing $HERMES_HOME to $backup_path"
  mv "$HERMES_HOME" "$backup_path"
fi

mkdir -p "$(dirname "$HERMES_HOME")"

log "Cloning Hermes backup into $HERMES_HOME"
git clone --branch "$HERMES_BACKUP_BRANCH" "$remote" "$HERMES_HOME"
decrypt_sensitive_files "$HERMES_HOME"

if command -v hermes >/dev/null 2>&1; then
  log "Running hermes doctor..."
  hermes doctor || true
fi

log "Restore complete."
