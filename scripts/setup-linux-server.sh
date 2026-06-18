#!/usr/bin/env bash
set -euo pipefail

INSTALL_DEV_TOOLS="${INSTALL_DEV_TOOLS:-1}"
INSTALL_HERMES="${INSTALL_HERMES:-1}"
SYSTEM_UPGRADE="${SYSTEM_UPGRADE:-1}"
ASSUME_YES="${ASSUME_YES:-1}"

usage() {
  cat <<'USAGE'
Usage:
  setup-linux-server.sh [options]

Options:
  --skip-dev-tools   Do not install Linux toolchain packages.
  --skip-hermes      Do not install Hermes Agent.
  --skip-upgrade     Do not upgrade existing system packages.
  --no-assume-yes    Let the package manager ask confirmation questions.
  -h, --help         Show this help.

Environment:
  INSTALL_DEV_TOOLS=0|1      Default: 1
  INSTALL_HERMES=0|1         Default: 1
  SYSTEM_UPGRADE=0|1         Default: 1
  ASSUME_YES=0|1             Default: 1
  HERMES_INSTALL_ARGS="..."  Optional args passed to the Hermes installer.

Examples:
  ./scripts/setup-linux-server.sh
  ./scripts/setup-linux-server.sh --skip-hermes
  HERMES_INSTALL_ARGS="--skip-browser" ./scripts/setup-linux-server.sh
USAGE
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --skip-dev-tools)
      INSTALL_DEV_TOOLS=0
      ;;
    --skip-hermes)
      INSTALL_HERMES=0
      ;;
    --skip-upgrade)
      SYSTEM_UPGRADE=0
      ;;
    --no-assume-yes)
      ASSUME_YES=0
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'Unknown option: %s\n\n' "$1" >&2
      usage >&2
      exit 1
      ;;
  esac
  shift
done

log() {
  printf '[server-setup] %s\n' "$*"
}

die() {
  printf '[server-setup] ERROR: %s\n' "$*" >&2
  exit 1
}

run_as_root() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    die "This step needs root privileges. Install sudo or run the script as root."
  fi
}

detect_package_manager() {
  if command -v apt-get >/dev/null 2>&1; then
    printf 'apt\n'
  elif command -v dnf >/dev/null 2>&1; then
    printf 'dnf\n'
  elif command -v yum >/dev/null 2>&1; then
    printf 'yum\n'
  elif command -v pacman >/dev/null 2>&1; then
    printf 'pacman\n'
  elif command -v zypper >/dev/null 2>&1; then
    printf 'zypper\n'
  else
    die "Unsupported Linux package manager. Install packages manually, then run Hermes install."
  fi
}

yes_flag() {
  case "$1" in
    apt|dnf|yum|zypper)
      [ "$ASSUME_YES" = "1" ] && printf '%s\n' "-y"
      ;;
    pacman)
      [ "$ASSUME_YES" = "1" ] && printf '%s\n' "--noconfirm"
      ;;
  esac
}

try_install_packages() {
  pm="$1"
  shift
  confirm_args=()
  flag="$(yes_flag "$pm")"
  if [ -n "$flag" ]; then
    confirm_args=("$flag")
  fi

  case "$pm" in
    apt)
      run_as_root env DEBIAN_FRONTEND=noninteractive apt-get update
      if ! run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install "${confirm_args[@]}" --no-install-recommends "$@"; then
        log "Bulk apt install failed. Retrying packages one by one so unavailable extras do not stop the whole setup."
        for package in "$@"; do
          run_as_root env DEBIAN_FRONTEND=noninteractive apt-get install "${confirm_args[@]}" --no-install-recommends "$package" || log "Skipped unavailable package: $package"
        done
      fi
      ;;
    dnf)
      if ! run_as_root dnf install "${confirm_args[@]}" "$@"; then
        log "Bulk dnf install failed. Retrying packages one by one."
        for package in "$@"; do
          run_as_root dnf install "${confirm_args[@]}" "$package" || log "Skipped unavailable package: $package"
        done
      fi
      ;;
    yum)
      if ! run_as_root yum install "${confirm_args[@]}" "$@"; then
        log "Bulk yum install failed. Retrying packages one by one."
        for package in "$@"; do
          run_as_root yum install "${confirm_args[@]}" "$package" || log "Skipped unavailable package: $package"
        done
      fi
      ;;
    pacman)
      run_as_root pacman -Sy --needed "${confirm_args[@]}" "$@"
      ;;
    zypper)
      run_as_root zypper refresh
      if ! run_as_root zypper install "${confirm_args[@]}" "$@"; then
        log "Bulk zypper install failed. Retrying packages one by one."
        for package in "$@"; do
          run_as_root zypper install "${confirm_args[@]}" "$package" || log "Skipped unavailable package: $package"
        done
      fi
      ;;
  esac
}

upgrade_system() {
  pm="$(detect_package_manager)"
  confirm_args=()
  flag="$(yes_flag "$pm")"
  if [ -n "$flag" ]; then
    confirm_args=("$flag")
  fi

  log "Updating package indexes and upgrading existing packages..."

  case "$pm" in
    apt)
      run_as_root env DEBIAN_FRONTEND=noninteractive apt-get update
      run_as_root env DEBIAN_FRONTEND=noninteractive apt-get upgrade "${confirm_args[@]}"
      ;;
    dnf)
      run_as_root dnf upgrade "${confirm_args[@]}"
      ;;
    yum)
      run_as_root yum update "${confirm_args[@]}"
      ;;
    pacman)
      run_as_root pacman -Syu "${confirm_args[@]}"
      ;;
    zypper)
      run_as_root zypper refresh
      run_as_root zypper update "${confirm_args[@]}"
      ;;
  esac
}

install_dev_tools() {
  pm="$(detect_package_manager)"
  log "Detected package manager: $pm"

  case "$pm" in
    apt)
      packages=(
        bash ca-certificates curl git openssh-client rsync jq unzip zip tar gzip xz-utils openssl
        build-essential gcc g++ make cmake pkg-config
        python3 python3-dev python3-pip python3-venv
        nodejs npm
        default-jdk maven gradle
        ripgrep fd-find ffmpeg
      )
      ;;
    dnf)
      packages=(
        bash ca-certificates curl git openssh-clients rsync jq unzip zip tar gzip xz openssl
        gcc gcc-c++ make cmake pkgconf-pkg-config
        python3 python3-devel python3-pip
        nodejs npm
        java-latest-openjdk-devel maven gradle
        ripgrep fd-find ffmpeg
      )
      ;;
    yum)
      packages=(
        bash ca-certificates curl git openssh-clients rsync jq unzip zip tar gzip xz openssl
        gcc gcc-c++ make cmake pkgconfig
        python3 python3-devel python3-pip
        nodejs npm
        java-17-openjdk-devel maven gradle
        ripgrep ffmpeg
      )
      ;;
    pacman)
      packages=(
        bash ca-certificates curl git openssh rsync jq unzip zip tar gzip xz openssl
        base-devel gcc make cmake pkgconf
        python python-pip
        nodejs npm
        jdk-openjdk maven gradle
        ripgrep fd ffmpeg
      )
      ;;
    zypper)
      packages=(
        bash ca-certificates curl git openssh rsync jq unzip zip tar gzip xz openssl
        gcc gcc-c++ make cmake pkg-config
        python3 python3-devel python3-pip
        nodejs npm
        java-17-openjdk-devel maven gradle
        ripgrep fd ffmpeg
      )
      ;;
  esac

  try_install_packages "$pm" "${packages[@]}"
}

ensure_local_bin_on_path() {
  mkdir -p "$HOME/.local/bin"

  case ":$PATH:" in
    *":$HOME/.local/bin:"*)
      return 0
      ;;
  esac

  for rc_file in "$HOME/.profile" "$HOME/.bashrc"; do
    if [ -f "$rc_file" ] && ! grep -F 'export PATH="$HOME/.local/bin:$PATH"' "$rc_file" >/dev/null 2>&1; then
      printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$rc_file"
      log "Added ~/.local/bin to PATH in $rc_file"
    fi
  done
}

install_hermes() {
  if command -v hermes >/dev/null 2>&1; then
    log "Hermes already installed: $(command -v hermes)"
    return 0
  fi

  command -v curl >/dev/null 2>&1 || die "curl is required to install Hermes."
  command -v git >/dev/null 2>&1 || die "git is required to install Hermes."

  log "Installing Hermes Agent..."
  if [ -n "${HERMES_INSTALL_ARGS:-}" ]; then
    # shellcheck disable=SC2086
    curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- $HERMES_INSTALL_ARGS
  else
    curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
  fi

  ensure_local_bin_on_path
}

print_versions() {
  log "Installed tool versions:"
  command -v git >/dev/null 2>&1 && git --version || true
  command -v python3 >/dev/null 2>&1 && python3 --version || true
  command -v node >/dev/null 2>&1 && node --version || true
  command -v npm >/dev/null 2>&1 && npm --version || true
  command -v javac >/dev/null 2>&1 && javac -version || true
  command -v gcc >/dev/null 2>&1 && gcc --version | head -n 1 || true
  command -v g++ >/dev/null 2>&1 && g++ --version | head -n 1 || true
  command -v hermes >/dev/null 2>&1 && hermes --version || true
}

if [ "$(uname -s)" != "Linux" ]; then
  die "This script is for Linux servers only."
fi

if [ "$SYSTEM_UPGRADE" = "1" ]; then
  upgrade_system
else
  log "Skipping system package upgrade."
fi

if [ "$INSTALL_DEV_TOOLS" = "1" ]; then
  install_dev_tools
else
  log "Skipping Linux dev tools."
fi

if [ "$INSTALL_HERMES" = "1" ]; then
  install_hermes
else
  log "Skipping Hermes install."
fi

print_versions

log "Server setup complete. Reload your shell before using newly added PATH entries."
