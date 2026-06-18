#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/hermes-git-common.sh
. "$SCRIPT_DIR/hermes-git-common.sh"
load_local_env "$SCRIPT_DIR"

message="${1:-Hermes backup $(timestamp_utc)}"

[ -d "$HERMES_HOME/.git" ] || die "$HERMES_HOME is not a Git repo. Run setup-hermes-git-backup.sh first."
install_hermes_gitignore "$HERMES_HOME"

remote="$(git -C "$HERMES_HOME" remote get-url origin 2>/dev/null || true)"
[ -n "$remote" ] || die "$HERMES_HOME has no origin remote. Run setup-hermes-git-backup.sh first."

cleanup_all() {
  resume_hermes_gateway
  cleanup_git_askpass
}
trap cleanup_all EXIT

setup_git_askpass
check_remote_access "$remote"
pause_hermes_gateway
ensure_git_identity "$HERMES_HOME"
encrypt_sensitive_files "$HERMES_HOME"
untrack_plain_sensitive_files "$HERMES_HOME"

commit_all_if_needed "$HERMES_HOME" "$message" || true

branch="$(git -C "$HERMES_HOME" rev-parse --abbrev-ref HEAD)"
[ "$branch" != "HEAD" ] || branch="$HERMES_BACKUP_BRANCH"

log "Pushing Hermes backup on branch $branch"
git -C "$HERMES_HOME" push -u origin "$branch"

log "Backup complete."
