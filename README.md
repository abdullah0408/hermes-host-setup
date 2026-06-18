# Hermes Direct Git Backup

This project is a **host-machine** setup, not Docker. It makes the live Hermes data folder, `~/.hermes`, point directly at a private GitHub repo.

```text
Hermes runs on the machine
commands run on the machine
~/.hermes is the live Hermes state
~/.hermes is also the Git repo
GitHub is the backup/restore remote
```

## What This Does Not Do

The backup scripts do **not** install Hermes. They only manage Git backup and restore for `~/.hermes`.

Install Hermes separately first, or use the Linux server setup script in this repo.

Official Hermes CLI install command:

```bash
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
```

After installing Hermes:

```bash
source ~/.bashrc 2>/dev/null || true
hermes setup
```

Hermes docs say the installer handles Hermes dependencies like Python, Node.js, ripgrep, and ffmpeg, but this repo also includes a Linux server bootstrap script for your wider dev toolchain.

## Files

```text
scripts/setup-linux-server.sh        Install Linux tools, and optionally Hermes
scripts/setup-hermes-git-backup.sh   First-time setup: make ~/.hermes a Git repo
scripts/backup-hermes.sh             Commit and push current ~/.hermes state
scripts/restore-hermes.sh            Clone or pull GitHub backup into ~/.hermes
scripts/hermes-git-common.sh         Shared helpers used by the backup scripts
templates/hermes.gitignore           .gitignore installed into ~/.hermes
hermes-git.env.example               Optional local config template
```

## Security

This is a filesystem backup. The scripts encrypt sensitive plaintext files before committing them.

By default, these files are encrypted:

```text
~/.hermes/.env
~/.hermes/auth.json
```

GitHub receives:

```text
~/.hermes/.env.enc
~/.hermes/auth.json.enc
```

Git ignores the plaintext files:

```text
~/.hermes/.env
~/.hermes/auth.json
```

You still should use a **private GitHub repo**, because memories and sessions can contain private information:

```text
~/.hermes/memories/
~/.hermes/sessions/
```

Prefer SSH auth:

```bash
HERMES_GIT_REMOTE="git@github.com:YOUR_USERNAME/hermes-home.git"
```

HTTPS also works if GitHub auth is already available through Git Credential Manager, `gh auth login`, or `GITHUB_TOKEN`.

Set a separate encryption passphrase in `hermes-git.env`:

```bash
HERMES_ENCRYPTION_PASSPHRASE="use-a-long-random-passphrase"
```

This is separate from `GITHUB_TOKEN` on purpose. If your GitHub token changes, old encrypted Hermes files should still be decryptable.

## Linux Server Setup

On a fresh Linux server, clone this setup repo, then run:

```bash
cd /path/to/this/repo
./scripts/setup-linux-server.sh
```

It first updates package indexes and upgrades existing system packages. Then it installs common host tools:

```text
Git, SSH client, curl, rsync, jq, zip/unzip
OpenSSL
C/C++ build tools, make, cmake, pkg-config
Python 3, pip, venv
Node.js, npm
Java JDK, Maven, Gradle
ripgrep, fd, ffmpeg when available
Hermes Agent by default
```

Skip Hermes install if you only want the toolchain:

```bash
./scripts/setup-linux-server.sh --skip-hermes
```

Skip system package upgrade if you only want to install missing tools:

```bash
./scripts/setup-linux-server.sh --skip-upgrade
```

Pass Hermes installer options like this:

```bash
HERMES_INSTALL_ARGS="--skip-browser" ./scripts/setup-linux-server.sh
```

By default, the server setup script does **not** pass `--skip-setup`. That means the Hermes installer uses its normal behavior and may run the interactive setup wizard.

If you want to install Hermes but leave configuration for later, explicitly pass:

```bash
HERMES_INSTALL_ARGS="--skip-setup" ./scripts/setup-linux-server.sh
```

By default, the server setup script also does **not** pass `--skip-browser`. That means the Hermes installer uses its normal behavior and tries to install browser/Playwright support. Set `HERMES_INSTALL_ARGS="--skip-browser"` only if you want to skip browser support.

Common Hermes installer arguments:

```text
--no-venv             Do not create Python virtual environment
--skip-setup          Skip interactive Hermes setup wizard
--skip-browser        Skip Playwright/Chromium install
--no-playwright       Same as --skip-browser
--no-skills           Do not seed bundled skills
--branch NAME         Install from a specific Git branch
--commit SHA          Pin install to a specific commit
--dir PATH            Install Hermes code into a custom directory
--hermes-home PATH    Set Hermes data directory
--non-interactive     Skip stages needing user input
--include-desktop     Also build desktop app
--ensure DEPS         Install only selected deps
--postinstall         Run post-install setup only
--manifest            Print desktop bootstrap manifest JSON
--stage NAME          Run one desktop bootstrap stage
--json                Print JSON result for --stage
-h, --help            Show help
```

For `--ensure`, supported dependency names are:

```text
node
browser
ripgrep
ffmpeg
```

The server setup script supports common Linux package managers: `apt`, `dnf`, `yum`, `pacman`, and `zypper`. Some packages may have different names or may not exist on every distro; the script retries packages individually and reports skipped extras.

## First-Time Backup Setup

Create an empty private GitHub repo first, for example:

```text
github.com/YOUR_USERNAME/hermes-home
```

Then configure this project:

```bash
cd "/Users/abdullah/Documents/linux ui"
cp hermes-git.env.example hermes-git.env
```

Edit `hermes-git.env`:

```bash
HERMES_GIT_REMOTE="git@github.com:YOUR_USERNAME/hermes-home.git"
HERMES_ENCRYPTION_PASSPHRASE="use-a-long-random-passphrase"
```

Run:

```bash
./scripts/setup-hermes-git-backup.sh
```

That script:

```text
creates ~/.hermes if missing
installs ~/.hermes/.gitignore from templates/hermes.gitignore
checks GitHub access
runs git init inside ~/.hermes
sets origin to your private repo
stops Hermes gateway for a cleaner snapshot
encrypts ~/.hermes/.env to ~/.hermes/.env.enc if it exists
encrypts ~/.hermes/auth.json to ~/.hermes/auth.json.enc if it exists
removes plaintext sensitive files from Git tracking if needed
commits current Hermes files
pushes to GitHub
starts Hermes gateway again
```

## Manual Backup

After first-time setup, back up anytime:

```bash
./scripts/backup-hermes.sh
```

Custom commit message:

```bash
./scripts/backup-hermes.sh "Hermes backup before changing model settings"
```

The backup script checks remote access first. If auth is missing, it stops with a clear message instead of continuing.

Before every commit, the backup script refreshes encrypted sensitive files:

```text
templates/hermes.gitignore -> ~/.hermes/.gitignore
.env       -> .env.enc
auth.json  -> auth.json.enc
```

If `.env` or `auth.json` exists and `HERMES_ENCRYPTION_PASSPHRASE` is empty, backup stops. This prevents accidentally pushing plaintext secrets or making an incomplete backup.

## Restore On A New Machine

Install Hermes first:

```bash
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
```

Then restore the backup directly into `~/.hermes`:

```bash
cd /path/to/this/repo
cp hermes-git.env.example hermes-git.env
```

Set `HERMES_GIT_REMOTE`, then run:

```bash
./scripts/restore-hermes.sh
```

If the repo contains `.env.enc` or `auth.json.enc`, set the same passphrase before restoring:

```bash
HERMES_ENCRYPTION_PASSPHRASE="same-passphrase-used-for-backup"
```

If `~/.hermes` already exists and is not empty, restore refuses to overwrite it. To move the old folder aside and restore anyway:

```bash
./scripts/restore-hermes.sh --force
```

The old folder is renamed like this:

```text
~/.hermes.before-restore.YYYYMMDD-HHMMSS
```

It is not deleted.

After clone or pull, the restore script decrypts:

```text
.env.enc       -> .env
auth.json.enc  -> auth.json
```

## Config

Optional local config lives in `hermes-git.env`, which is ignored by Git.

```bash
HERMES_HOME="$HOME/.hermes"
HERMES_GIT_REMOTE="git@github.com:YOUR_USERNAME/hermes-home.git"
HERMES_BACKUP_BRANCH="main"
HERMES_PAUSE_GATEWAY=1
HERMES_RESUME_GATEWAY=1
HERMES_ENCRYPTION_PASSPHRASE="use-a-long-random-passphrase"
HERMES_SENSITIVE_FILES=".env auth.json"
```

Gateway pause settings:

```text
1 / 1 = stop before backup/restore, start after
1 / 0 = stop before backup/restore, leave stopped
0 / 1 = harmless but pointless
0 / 0 = never stop/start
```

Recommended:

```bash
HERMES_PAUSE_GATEWAY=1
HERMES_RESUME_GATEWAY=1
```

Encryption settings:

```bash
HERMES_ENCRYPTION_CIPHER="aes-256-cbc"
HERMES_ENCRYPTION_ITERATIONS=200000
```

Do not change these after you already have encrypted files in GitHub unless you know what you are doing.

## Hermes .gitignore

The setup and backup scripts install this managed ignore file into `~/.hermes/.gitignore`:

```gitignore
# Hermes direct Git backup ignores

# Sensitive plaintext files are encrypted to *.enc before commit.
.env
auth.json

# Runtime locks and temporary files.
auth.lock
gateway.lock
gateway.pid
kanban.db.init.lock
*.lock
*.tmp
*.swp
*.db-wal
*.db-shm
.DS_Store

# Hermes config backup snapshots can be recreated or inspected locally if needed.
config.yaml.bak.*

# Logs and generated caches.
logs/
*.log
cache/
audio_cache/
image_cache/
context_length_cache.yaml
models_dev_cache.json
ollama_cloud_models_cache.json
provider_models_cache.json

# Runtime gateway/process state.
gateway/
gateway_state.json
processes.json

# Generated local execution sandboxes.
sandboxes/

# Install/runtime artifacts that can be recreated by the Hermes installer.
hermes-agent/
node/
bin/
```

These are intentionally backed up:

```text
SOUL.md
config.yaml
channel_directory.json
discord_threads.json
memories/
sessions/
skills/
cron/
hooks/
pairing/
state.db
kanban.db
.env.enc
auth.json.enc
```

## Normal Workflow

First machine:

```bash
./scripts/setup-linux-server.sh
hermes setup
./scripts/setup-hermes-git-backup.sh
```

Regular backup:

```bash
./scripts/backup-hermes.sh
```

New machine:

```bash
./scripts/setup-linux-server.sh
./scripts/restore-hermes.sh
hermes doctor
```
