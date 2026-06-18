#!/usr/bin/env bash

timestamp_utc() {
  date -u +%Y%m%d-%H%M%S
}

log() {
  printf '[hermes-git] %s\n' "$*"
}

die() {
  printf '[hermes-git] ERROR: %s\n' "$*" >&2
  exit 1
}

HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
HERMES_BACKUP_BRANCH="${HERMES_BACKUP_BRANCH:-main}"
HERMES_SENSITIVE_FILES="${HERMES_SENSITIVE_FILES:-.env auth.json}"
HERMES_ENCRYPTION_CIPHER="${HERMES_ENCRYPTION_CIPHER:-aes-256-cbc}"
HERMES_ENCRYPTION_ITERATIONS="${HERMES_ENCRYPTION_ITERATIONS:-200000}"
PROJECT_ROOT="${PROJECT_ROOT:-}"
GIT_ASKPASS_FILE="${GIT_ASKPASS_FILE:-}"
GATEWAY_PAUSED=0

normalize_github_remote() {
  remote="$1"

  case "$remote" in
    "")
      return 1
      ;;
    git@*|ssh://*|https://*|http://*)
      printf '%s\n' "$remote"
      ;;
    github.com/*)
      printf 'https://%s.git\n' "${remote%.git}"
      ;;
    */*)
      printf 'https://github.com/%s.git\n' "${remote%.git}"
      ;;
    *)
      printf '%s\n' "$remote"
      ;;
  esac
}

setup_git_askpass() {
  if [ -z "${GITHUB_TOKEN:-}" ]; then
    return 0
  fi

  GIT_ASKPASS_FILE="$(mktemp "${TMPDIR:-/tmp}/hermes-git-askpass.XXXXXX")"
  cat > "$GIT_ASKPASS_FILE" <<'ASKPASS'
#!/usr/bin/env bash
case "$1" in
  *Username*|*username*) printf '%s\n' "x-access-token" ;;
  *) printf '%s\n' "${GITHUB_TOKEN:-}" ;;
esac
ASKPASS
  chmod 700 "$GIT_ASKPASS_FILE"

  export GIT_ASKPASS="$GIT_ASKPASS_FILE"
  export GIT_TERMINAL_PROMPT=0
}

cleanup_git_askpass() {
  if [ -n "${GIT_ASKPASS_FILE:-}" ] && [ -f "$GIT_ASKPASS_FILE" ]; then
    rm -f "$GIT_ASKPASS_FILE"
  fi
}

check_remote_access() {
  remote="$1"

  log "Checking Git access to $remote"

  case "$remote" in
    git@*|ssh://*)
      if GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes}" git ls-remote "$remote" >/dev/null 2>&1; then
        return 0
      fi
      ;;
    *)
      if GIT_TERMINAL_PROMPT=0 git ls-remote "$remote" >/dev/null 2>&1; then
        return 0
      fi
      ;;
  esac

  cat >&2 <<EOF
[hermes-git] ERROR: Cannot access Git remote:
  $remote

Use one of these auth methods:
  - SSH remote with a GitHub SSH key: git@github.com:USER/REPO.git
  - HTTPS remote after GitHub auth is saved by Git Credential Manager or gh auth login
  - HTTPS remote with GITHUB_TOKEN exported or set in hermes-git.env

For a private Hermes backup repo, the token/key needs access to that repo.
EOF
  exit 1
}

install_hermes_gitignore() {
  repo="$1"
  template="$PROJECT_ROOT/templates/hermes.gitignore"

  [ -f "$template" ] || die "Missing Hermes gitignore template: $template"

  if [ -f "$repo/.gitignore" ] && ! grep -F 'Hermes direct Git backup ignores' "$repo/.gitignore" >/dev/null 2>&1; then
    backup_path="$repo/.gitignore.before-hermes-git.$(timestamp_utc)"
    cp "$repo/.gitignore" "$backup_path"
    log "Existing ~/.hermes/.gitignore saved to $backup_path"
  fi

  cp "$template" "$repo/.gitignore"
  log "Installed Hermes .gitignore at $repo/.gitignore"
}

require_openssl() {
  command -v openssl >/dev/null 2>&1 || die "openssl is required for encrypted sensitive-file backup."
}

encrypted_sensitive_path() {
  printf '%s.enc\n' "$1"
}

encrypt_sensitive_files() {
  repo="$1"
  found_sensitive=0

  for rel_path in $HERMES_SENSITIVE_FILES; do
    plain_path="$repo/$rel_path"
    enc_rel_path="$(encrypted_sensitive_path "$rel_path")"
    enc_path="$repo/$enc_rel_path"

    if [ ! -f "$plain_path" ]; then
      if [ -f "$enc_path" ]; then
        rm -f "$enc_path"
        log "Removed stale encrypted file: $enc_rel_path"
      fi
      continue
    fi

    found_sensitive=1
    [ -n "${HERMES_ENCRYPTION_PASSPHRASE:-}" ] || die "$rel_path exists. Set HERMES_ENCRYPTION_PASSPHRASE in hermes-git.env before backing it up."
    require_openssl

    mkdir -p "$(dirname "$enc_path")"
    tmp_path="$enc_path.tmp.$$"

    if ! printf '%s' "$HERMES_ENCRYPTION_PASSPHRASE" | openssl enc "-$HERMES_ENCRYPTION_CIPHER" -pbkdf2 -iter "$HERMES_ENCRYPTION_ITERATIONS" -salt -pass stdin -in "$plain_path" -out "$tmp_path"; then
      rm -f "$tmp_path"
      die "Failed to encrypt $rel_path"
    fi

    mv "$tmp_path" "$enc_path"
    chmod 600 "$enc_path" 2>/dev/null || true
    log "Encrypted $rel_path -> $enc_rel_path"
  done

  if [ "$found_sensitive" = "0" ]; then
    log "No sensitive plaintext files found to encrypt."
  fi
}

decrypt_sensitive_files() {
  repo="$1"
  found_encrypted=0

  for rel_path in $HERMES_SENSITIVE_FILES; do
    enc_rel_path="$(encrypted_sensitive_path "$rel_path")"
    enc_path="$repo/$enc_rel_path"
    plain_path="$repo/$rel_path"

    [ -f "$enc_path" ] || continue

    found_encrypted=1
    [ -n "${HERMES_ENCRYPTION_PASSPHRASE:-}" ] || die "$enc_rel_path exists. Set HERMES_ENCRYPTION_PASSPHRASE in hermes-git.env to restore $rel_path."
    require_openssl

    mkdir -p "$(dirname "$plain_path")"
    tmp_path="$plain_path.tmp.$$"

    if ! printf '%s' "$HERMES_ENCRYPTION_PASSPHRASE" | openssl enc -d "-$HERMES_ENCRYPTION_CIPHER" -pbkdf2 -iter "$HERMES_ENCRYPTION_ITERATIONS" -pass stdin -in "$enc_path" -out "$tmp_path"; then
      rm -f "$tmp_path"
      die "Failed to decrypt $enc_rel_path. Check HERMES_ENCRYPTION_PASSPHRASE."
    fi

    mv "$tmp_path" "$plain_path"
    chmod 600 "$plain_path" 2>/dev/null || true
    log "Decrypted $enc_rel_path -> $rel_path"
  done

  if [ "$found_encrypted" = "0" ]; then
    log "No encrypted sensitive files found to decrypt."
  fi
}

untrack_plain_sensitive_files() {
  repo="$1"

  for rel_path in $HERMES_SENSITIVE_FILES; do
    if git -C "$repo" ls-files --error-unmatch "$rel_path" >/dev/null 2>&1; then
      git -C "$repo" rm --cached -- "$rel_path" >/dev/null
      log "Removed plaintext $rel_path from Git tracking; local file kept."
    fi
  done
}

pause_hermes_gateway() {
  if [ "${HERMES_PAUSE_GATEWAY:-1}" != "1" ]; then
    return 0
  fi

  if command -v hermes >/dev/null 2>&1; then
    log "Stopping Hermes gateway before touching filesystem state..."
    hermes gateway stop >/dev/null 2>&1 || true
    GATEWAY_PAUSED=1
  fi
}

resume_hermes_gateway() {
  if [ "$GATEWAY_PAUSED" != "1" ]; then
    return 0
  fi

  if [ "${HERMES_RESUME_GATEWAY:-1}" != "1" ]; then
    return 0
  fi

  if command -v hermes >/dev/null 2>&1; then
    log "Starting Hermes gateway again..."
    hermes gateway start >/dev/null 2>&1 || true
  fi
}

ensure_git_identity() {
  repo="$1"

  if ! git -C "$repo" config user.email >/dev/null 2>&1; then
    git -C "$repo" config user.email "${HERMES_GIT_USER_EMAIL:-hermes-backup@localhost}"
  fi

  if ! git -C "$repo" config user.name >/dev/null 2>&1; then
    git -C "$repo" config user.name "${HERMES_GIT_USER_NAME:-Hermes Backup}"
  fi
}

commit_all_if_needed() {
  repo="$1"
  message="$2"

  git -C "$repo" add -A

  if git -C "$repo" diff --cached --quiet; then
    log "No Hermes changes to commit."
    return 1
  fi

  git -C "$repo" commit -m "$message"
  return 0
}

load_local_env() {
  script_dir="$1"
  PROJECT_ROOT="$(cd "$script_dir/.." && pwd)"
  env_file="$PROJECT_ROOT/hermes-git.env"

  if [ -f "$env_file" ]; then
    set -a
    # shellcheck disable=SC1090
    . "$env_file"
    set +a
  fi
}
