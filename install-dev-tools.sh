#!/usr/bin/env bash
# Dev tools installer for Linux: installs OR updates every dev tool and AI CLI.
#
#   bash install-dev-tools.sh [options]
#
# Run it again any time to update everything. Safe to re-run: each step checks
# what is already there and only installs or updates what is needed.
# It never signs in or out of anything, never reads or changes credential files,
# and never installs or enrolls Cloudflare WARP.
#
# Tools (on by default):
#   system        git, curl, jq, tar, unzip, ca-certificates, gnupg, Python 3 + pip + venv
#   build-tools   gcc, g++, make
#   ShellCheck    shell script linter
#   ripgrep       rg
#   fd            fast file finder
#   gh            GitHub CLI (GitHub's own apt/dnf source)
#   gcloud        Google Cloud CLI (Google's own apt/dnf source)
#   node          Node.js LTS via nvm (your own folder, no sudo); a system Node 22.18+ is kept
#   uv            uv (Astral's official installer, or "uv self update")
#   cf            Cloudflare CLI (npm; needs Node.js 22.18+)
#   claude        Claude Code (Anthropic's native installer, or "claude update")
#   codex         OpenAI Codex CLI (updated the way it was installed; fresh = OpenAI's installer)
#   grok          Grok Build, unified 2.x channel only (xAI's unified installer, or "grok update")
#   antigravity   Google Antigravity CLI "agy" (Google's installer, or "agy update")
#   claude-plugins  Claude Code plugins: Codex, Grok Build, second-opinion, Conductor
#   agy-plugins     Antigravity plugin: Conductor
# Off by default (add with --with-<name>):
#   docker        Docker Engine (Docker's official installer)
#   glab          GitLab CLI
#   psql          PostgreSQL command-line client (no server)
#
# Options:
#   --dry-run         show what would be done, change nothing
#   --check           only show installed versions and the Grok channel, change nothing
#   --skip-apt        don't use apt/dnf or sudo (system packages are only checked)
#   --no-<name>       leave a tool out for this run
#   --with-<name>     include a tool that is off by default
#   --only=<a,b>      only these tools
#   --no-plugins      leave out claude-plugins and agy-plugins
#   --no-log          don't write a log file
#   --help            this help

set -uo pipefail

print_help() { awk 'NR>1 && /^#/ { sub(/^# ?/, ""); print; next } NR>1 { exit }' "$0"; }

ALL_TOOLS=(system build-tools shellcheck ripgrep fd gh gcloud node uv cf claude codex grok antigravity claude-plugins agy-plugins docker glab psql)
DEFAULT_OFF=(docker glab psql)
DRY=0 CHECK=0 SKIP_APT=0 NO_LOG=0
NO=() WITH=() ONLY=()
for arg in "$@"; do
  case "$arg" in
    --dry-run | -n) DRY=1 ;;
    --check) CHECK=1 ;;
    --skip-apt) SKIP_APT=1 ;;
    --no-log) NO_LOG=1 ;;
    --no-plugins) NO+=(claude-plugins agy-plugins) ;;
    --no-*) NO+=("${arg#--no-}") ;;
    --with-*) WITH+=("${arg#--with-}") ;;
    --only=*) IFS=',' read -ra ONLY <<<"${arg#--only=}" ;;
    --skip=*) IFS=',' read -ra parts <<<"${arg#--skip=}"; NO+=("${parts[@]}") ;;
    -h | --help) print_help; exit 0 ;;
    *) echo "Unknown option: $arg (try --help)" >&2; exit 2 ;;
  esac
done

canonical() { # nicknames -> tool names
  case "$1" in
    rg) echo ripgrep ;; agy | gemini) echo antigravity ;; claude-code) echo claude ;;
    cloudflare) echo cf ;; gitlab) echo glab ;; postgres | postgresql) echo psql ;;
    python | git | curl | jq) echo system ;; plugins) echo claude-plugins ;;
    *) echo "$1" ;;
  esac
}
in_list() { local x="$1"; shift; local y; for y in "$@"; do [ "$x" = "$y" ] && return 0; done; return 1; }
norm=()
for n in ${NO[@]+"${NO[@]}"}; do n="$(canonical "$n")"; in_list "$n" "${ALL_TOOLS[@]}" || { echo "Unknown tool name: $n (try --help)" >&2; exit 2; }; norm+=("$n"); done
NO=(${norm[@]+"${norm[@]}"})
norm=()
for n in ${WITH[@]+"${WITH[@]}"}; do n="$(canonical "$n")"; in_list "$n" "${ALL_TOOLS[@]}" || { echo "Unknown tool name: $n (try --help)" >&2; exit 2; }; norm+=("$n"); done
WITH=(${norm[@]+"${norm[@]}"})
norm=()
for n in ${ONLY[@]+"${ONLY[@]}"}; do n="$(canonical "$(echo "$n" | tr -d ' ')")"; in_list "$n" "${ALL_TOOLS[@]}" || { echo "Unknown tool name: $n (try --help)" >&2; exit 2; }; norm+=("$n"); done
ONLY=(${norm[@]+"${norm[@]}"})

selected() { # $1 = tool
  if [ "${#ONLY[@]}" -gt 0 ]; then in_list "$1" "${ONLY[@]}" || return 1
  elif in_list "$1" "${DEFAULT_OFF[@]}" && ! in_list "$1" ${WITH[@]+"${WITH[@]}"}; then return 1
  fi
  in_list "$1" ${NO[@]+"${NO[@]}"} && return 1
  return 0
}

NVM_VERSION="v0.42.0"
GROK_UNIFIED_URL="https://x.ai/cli/unified/install.sh"
PATH_MARK="# Added by the dev-tools installer"

# ---------- output helpers ----------
if [ -t 1 ]; then B=$'\e[1m'; G=$'\e[32m'; Y=$'\e[33m'; R=$'\e[31m'; N=$'\e[0m'; else B=; G=; Y=; R=; N=; fi
section() { printf '\n%s== %s ==%s\n' "$B" "$1" "$N"; }
note() { printf '  %s\n' "$1"; }
warn() { printf '%s  ! %s%s\n' "$Y" "$1" "$N"; }
have() { command -v "$1" >/dev/null 2>&1; }
# Prints the command it would run; runs it unless --dry-run.
run() {
  if [ "$DRY" = 1 ]; then printf '  [dry-run] would run: %s\n' "$*"; return 0; fi
  "$@"
}

RESULTS=()
FAILED=0
record() { RESULTS+=("$1|$2|$3"); }

SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"
if have apt-get; then PM=apt
elif have dnf; then PM=dnf
else PM=none
fi
if [ "$SKIP_APT" = 1 ]; then PM=none; fi
CAN_SUDO=1
if [ -n "$SUDO" ] && [ "$PM" != none ] && ! { sudo -n true 2>/dev/null || [ -t 0 ]; }; then CAN_SUDO=0; fi

APT_FRESH=0
pm_update() { if [ "$PM" = apt ]; then run $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update -y -q && APT_FRESH=1; fi; }
pm_update_once() { [ "$APT_FRESH" = 1 ] || pm_update; }
pm_install() { # installs packages, or upgrades them if already installed
  if [ "$PM" = none ]; then
    local c missing=()
    for c in "$@"; do :; done
    return 1
  fi
  if [ "$CAN_SUDO" = 0 ]; then warn "sudo needs a password and there's no terminal to ask on; skipping system packages."; return 1; fi
  case "$PM" in
    apt) run $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -q "$@" ;;
    dnf) run $SUDO dnf install -y -q "$@" && { run $SUDO dnf upgrade -y -q "$@" || true; } ;;
  esac
}
# When apt/dnf isn't used: succeed if every listed command exists.
need_cmds() {
  local c missing=()
  for c in "$@"; do have "$c" || missing+=("$c"); done
  if [ "${#missing[@]}" -gt 0 ]; then warn "Not installed: ${missing[*]}. Install them with your system's package manager."; return 1; fi
  note "Already installed: $*"
}

path_listed() { # $1 = folder; true if a startup file already puts it (or $HOME/...) on PATH
  local d="$1" alt="${1/#$HOME/\$HOME}" alt2="${1/#$HOME/~}" f re
  re="$(printf '%s\n' "$d" "$alt" "$alt2" | sed 's/[][\\.^$*+?(){}|]/\\&/g' | paste -sd'|')"
  for f in "$HOME/.bashrc" "$HOME/.profile" "$HOME/.zshrc" "$HOME/.bash_profile"; do
    [ -f "$f" ] || continue
    grep -qsE "^[[:space:]]*(export[[:space:]]+)?PATH=.*($re)" "$f" && return 0
  done
  return 1
}
add_to_path_files() { # makes new terminals find commands in $1
  local line="export PATH=\"$1:\$PATH\""
  if [ "$DRY" = 1 ]; then
    path_listed "$1" || printf '  [dry-run] would add %s to PATH in ~/.bashrc and ~/.profile\n' "$1"
    return 0
  fi
  local f
  for f in "$HOME/.bashrc" "$HOME/.profile" "$HOME/.zshrc"; do
    if [ -f "$f" ] || [ "$f" = "$HOME/.bashrc" ]; then
      path_listed "$1" || grep -qsF "$line" "$f" || printf '\n%s\n%s\n' "$PATH_MARK" "$line" >>"$f"
    fi
  done
}
use_dir() { # add a folder to PATH now and for new terminals
  [ -d "$1" ] || return 0
  case ":$PATH:" in *":$1:"*) ;; *) export PATH="$1:$PATH" ;; esac
  add_to_path_files "$1"
}
find_cmd() { # $1 = command; after an installer, find it even if it isn't on PATH yet
  hash -r
  have "$1" && return 0
  local d
  for d in "$HOME/.local/bin" "$HOME/bin" "$HOME/.$1/bin" "$HOME/.$1"; do
    if [ -x "$d/$1" ]; then use_dir "$d"; hash -r; return 0; fi
  done
  if [ "$DRY" = 1 ]; then note "[dry-run] $1 isn't installed yet."; return 0; fi
  warn "The installer finished, but the '$1' command can't be found. Open a new terminal and run this again."
  return 1
}
fetch_and_run() { # $1 = official installer URL; other args go to bash
  local url="$1"; shift
  if [ "$DRY" = 1 ]; then printf '  [dry-run] would download and run: %s %s\n' "$url" "$*"; return 0; fi
  local script
  script="$(curl -fsSL "$url")" || { warn "Couldn't download $url"; return 1; }
  [ -n "$script" ] || { warn "$url was empty"; return 1; }
  bash -c "$script" _ "$@" </dev/null
}

# ---------- Grok Build: unified release feed only ----------
grok_version() {
  local output
  output="$("$1" --version 2>/dev/null </dev/null)" || return 1
  grep -oE '[0-9]+\.[0-9]+\.[0-9]+' <<<"$output" | head -1
}
grok_cfg_channel() {
  [ -e "$1" ] || [ -L "$1" ] || return 0
  [ -f "$1" ] && [ -r "$1" ] || return 2
  awk '
    /^[[:space:]]*\[/ { cli = ($0 ~ /^[[:space:]]*\[cli\][[:space:]]*(#.*)?$/) }
    cli && /^[[:space:]]*channel[[:space:]]*=/ {
      if (seen++ || $0 !~ /=[[:space:]]*("[a-zA-Z0-9_-]+"|\047[a-zA-Z0-9_-]+\047)[[:space:]]*(#.*)?$/) exit 2
      sub(/^[^=]*=[[:space:]]*["\047]/, "")
      sub(/["\047].*$/, "")
      channel = $0
    }
    END { print channel }
  ' "$1"
}
grok_cfg_has_table() { grep -qE "^[[:space:]]*\[cli\.channels\.$2\][[:space:]]*(#.*)?\$" "$1" 2>/dev/null; }
# Prints unified | legacy | fresh | bad:<reason>
grok_classify() {
  local home="$1" bin="$1/bin/grok" cfg="$1/config.toml" ch ver real host
  ch="$(grok_cfg_channel "$cfg")" || { echo "bad:invalid or unreadable config.toml channel"; return; }
  host="$home/bin/agent-host"
  if [ ! -e "$bin" ] && [ ! -L "$bin" ]; then
    if [ -n "$ch" ] || [ -e "$host" ] || [ -L "$host" ] || [ -e "$home/channel-switch.json" ] ||
        grep -qsE '^[[:space:]]*\[cli\.channels\.unified' "$cfg"; then
      echo "bad:channel or switch markers without a managed grok binary"; return
    fi
    echo fresh; return
  fi
  [ -x "$bin" ] && [ -L "$bin" ] || { echo "bad:$bin is not a managed executable link"; return; }
  real="$(readlink -f "$bin")"
  case "$real" in
    "$home"/downloads/agent-host-*)
      if [ ! -L "$host" ] || [ "$(readlink -f "$host")" != "$real" ]; then
        echo "bad:grok and agent-host do not point to the same managed download"; return
      fi
      case "$(readlink "$bin")" in agent-host | "$host") ;; *) echo "bad:grok doesn't link to agent-host"; return ;; esac
      case "$ch" in unified | unified-alpha | unified-stable) ;; *) echo "bad:unified binary but config channel is '${ch:-missing}'"; return ;; esac
      grok_cfg_has_table "$cfg" "$ch" || { echo "bad:config.toml has no [cli.channels.$ch] table"; return; }
      ver="$(grok_version "$bin")" && [ -n "$ver" ] || { echo "bad:grok --version did not report an X.Y.Z version"; return; }
      echo unified ;;
    "$home"/downloads/grok-*)
      case "$ch" in '' | stable | alpha) ;; *) echo "bad:legacy layout but channel '$ch'"; return ;; esac
      if [ -e "$home/channel-switch.json" ]; then echo "bad:legacy layout with unified switch record"; return; fi
      ver="$(grok_version "$bin")"
      case "${ver%%.*}" in 1) ;; *) echo "bad:legacy layout without a 1.x version"; return ;; esac
      echo legacy ;;
    *) echo "bad:unrecognised Grok executable layout" ;;
  esac
}
grok_home() { readlink -m "${GROK_HOME:-$HOME/.grok}"; }
grok_check_path() { # returns 2 when a foreign command shadows the managed binary; 1 when not on PATH
  local active
  active="$(command -v grok 2>/dev/null)" || return 1
  if [ -x "$1" ] && [ "$(readlink -f "$active")" = "$(readlink -f "$1")" ]; then return 0; fi
  warn "Another 'grok' command ($active) shadows $1. Remove it or put $1's folder first on PATH."
  return 2
}
grok_signin_note() { # read-only status; never logs in or out
  local out rc=0
  have timeout || return 0
  out="$(timeout 20 "$1" models 2>&1 </dev/null)" || rc=$?
  if grep -qiE 'not (authenticated|signed in|logged in)|please (log|sign) ?in|run .?grok login' <<<"$out"; then
    note "Grok is installed but signed out. Sign in yourself when convenient: run  grok login"
  elif [ "$rc" -ne 0 ] || [ -z "$out" ]; then
    note "Grok sign-in could not be checked (the status check did not finish cleanly)."
  fi
}

# ---------- Node.js / npm ----------
load_nvm() {
  export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
  if [ -s "$NVM_DIR/nvm.sh" ]; then
    set +u # nvm doesn't support strict mode
    # shellcheck disable=SC1091
    . "$NVM_DIR/nvm.sh"
    set -u
  fi
}
node_new_enough() { node -e 'const [a,b]=process.versions.node.split(".").map(Number); console.log(a>22||(a===22&&b>=18)?"yes":"no")' 2>/dev/null || echo no; }
npm_global_prefix() {
  local p
  p="$(npm prefix -g 2>/dev/null || true)"
  if [ -z "$p" ] || [ ! -d "$p" ]; then p="$(node -p "require('path').resolve(process.execPath, '..', '..')")"; fi
  printf '%s' "$p"
}
ensure_npm_global_writable() {
  local prefix
  prefix="$(npm_global_prefix)"
  if [ ! -w "$prefix" ] || { [ -d "$prefix/lib/node_modules" ] && [ ! -w "$prefix/lib/node_modules" ]; }; then
    note "Setting npm to install commands in your own folder (~/.local), so no sudo is needed."
    run npm config set prefix "$HOME/.local" || return 1
    [ "$DRY" = 1 ] || mkdir -p "$HOME/.local/bin"
    use_dir "$HOME/.local/bin"
  fi
}
npm_global() {
  if ! have npm; then
    if [ "$DRY" = 1 ]; then
      if selected node; then note "[dry-run] npm isn't installed yet; would run: npm install -g $* once Node.js is installed"
      else note "[dry-run] npm isn't installed and Node.js isn't selected in this run; this step needs Node.js first"; fi
      return 0
    fi
    warn "Needs Node.js first."
    return 1
  fi
  ensure_npm_global_writable || return 1
  run npm install -g --no-audit --no-fund --no-update-notifier --loglevel=error "$@" || return 1
  use_dir "$(npm_global_prefix)/bin"
  hash -r
}
npm_has_global() { npm ls -g --depth=0 "$1" >/dev/null 2>&1; }

# ======================= the tools =======================

t_system() {
  local pkgs
  case "$PM" in
    apt) pkgs=(git curl jq tar unzip ca-certificates gnupg python3 python3-pip python3-venv libatomic1 xz-utils) ;;
    dnf) pkgs=(git curl jq tar unzip ca-certificates gnupg2 python3 python3-pip libatomic xz) ;;
    *) need_cmds git curl jq tar python3; return $? ;;
  esac
  pm_update && pm_install "${pkgs[@]}"
}

t_build_tools() {
  case "$PM" in
    apt) pm_update_once && pm_install build-essential ;;
    dnf) pm_install gcc gcc-c++ make ;;
    *) need_cmds gcc make ;;
  esac
}

t_shellcheck() {
  case "$PM" in
    apt | dnf) pm_update_once && pm_install shellcheck ;;
    *) need_cmds shellcheck ;;
  esac
}

t_ripgrep() {
  case "$PM" in
    apt | dnf) pm_update_once && pm_install ripgrep ;;
    *) need_cmds rg ;;
  esac
}

t_fd() { # Debian/Ubuntu call it fdfind, so add the usual "fd" name
  case "$PM" in
    apt)
      pm_update_once && pm_install fd-find || return 1
      if [ "$DRY" = 0 ] && ! have fd && have fdfind; then
        mkdir -p "$HOME/.local/bin" && ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd" && use_dir "$HOME/.local/bin"
        hash -r
      fi ;;
    dnf) pm_install fd-find ;;
    *) need_cmds fd; return $? ;;
  esac
  [ "$DRY" = 1 ] || have fd || have fdfind
}

t_gh() {
  case "$PM" in
    apt)
      if [ ! -f /etc/apt/sources.list.d/github-cli.list ]; then
        if [ "$DRY" = 1 ]; then note "[dry-run] would add GitHub's apt source for gh"; else
          $SUDO mkdir -p -m 755 /etc/apt/keyrings &&
            curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | $SUDO tee /etc/apt/keyrings/githubcli-archive-keyring.gpg >/dev/null &&
            $SUDO chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg &&
            echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" |
            $SUDO tee /etc/apt/sources.list.d/github-cli.list >/dev/null || return 1
        fi
      fi
      pm_update && pm_install gh ;;
    dnf)
      if [ ! -f /etc/yum.repos.d/gh-cli.repo ]; then
        run bash -c "curl -fsSL https://cli.github.com/packages/rpm/gh-cli.repo | $SUDO tee /etc/yum.repos.d/gh-cli.repo >/dev/null" || return 1
      fi
      pm_install gh ;;
    *) need_cmds gh ;;
  esac
}

t_gcloud() {
  case "$PM" in
    apt)
      if [ ! -f /etc/apt/sources.list.d/google-cloud-sdk.list ]; then
        if [ "$DRY" = 1 ]; then note "[dry-run] would add Google's apt source for the Google Cloud CLI"; else
          curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg | $SUDO gpg --dearmor --yes -o /usr/share/keyrings/cloud.google.gpg &&
            echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" |
            $SUDO tee /etc/apt/sources.list.d/google-cloud-sdk.list >/dev/null || return 1
        fi
      fi
      pm_update && pm_install google-cloud-cli || return 1 ;;
    dnf)
      if [ ! -f /etc/yum.repos.d/google-cloud-sdk.repo ]; then
        if [ "$DRY" = 1 ]; then note "[dry-run] would add Google's dnf source for the Google Cloud CLI"; else
          $SUDO tee /etc/yum.repos.d/google-cloud-sdk.repo >/dev/null <<EOF || return 1
[google-cloud-cli]
name=Google Cloud CLI
baseurl=https://packages.cloud.google.com/yum/repos/cloud-sdk-el9-$(uname -m)
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://packages.cloud.google.com/yum/doc/rpm-package-key.gpg
EOF
        fi
      fi
      pm_install libxcrypt-compat 2>/dev/null || true
      pm_install google-cloud-cli || return 1 ;;
    *) need_cmds gcloud; return $? ;;
  esac
  hash -r
  [ "$DRY" = 1 ] || have gcloud
}

t_docker() { # only with --with-docker
  if have docker; then
    if { [ "$PM" = apt ] && dpkg -s docker-ce >/dev/null 2>&1; } || { [ "$PM" = dnf ] && rpm -q docker-ce >/dev/null 2>&1; }; then
      note "Updating Docker from Docker's own package source."
      pm_update && pm_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return 1
    else
      note "Docker is already installed; your system's updates keep it current."
    fi
  else
    [ "$PM" != none ] || { warn "Docker isn't installed, and apt/dnf isn't available here."; return 1; }
    note "Installing Docker with Docker's official installer (get.docker.com)."
    if [ "$DRY" = 1 ]; then note "[dry-run] would download and run https://get.docker.com as root"; else
      local script
      script="$(curl -fsSL https://get.docker.com)" || { warn "Couldn't download Docker's installer."; return 1; }
      printf '%s' "$script" | $SUDO sh || return 1
      if have systemctl; then $SUDO systemctl enable --now docker >/dev/null 2>&1 || true; fi
    fi
  fi
  if [ "$DRY" = 0 ] && [ -n "$SUDO" ] && ! id -nG "$(id -un)" 2>/dev/null | grep -qw docker; then
    $SUDO usermod -aG docker "$(id -un)" && note "Added you to the 'docker' group: log out and back in to use docker without sudo."
  fi
  hash -r
  [ "$DRY" = 1 ] || have docker
}

t_glab() { # GitLab CLI: latest official package from GitLab's releases
  local arch ext api url tmp release latest
  case "$(uname -m)" in x86_64 | amd64) arch=amd64 ;; aarch64 | arm64) arch=arm64 ;; *) warn "No glab package for $(uname -m)."; return 1 ;; esac
  case "$PM" in apt) ext=deb ;; dnf) ext=rpm ;; *) need_cmds glab; return $? ;; esac
  api="https://gitlab.com/api/v4/projects/gitlab-org%2Fcli/releases/permalink/latest"
  release="$(curl -fsSL --retry 4 --retry-delay 3 "$api")" || { warn "Couldn't reach GitLab to find the latest glab."; return 1; }
  latest="$(jq -r '.tag_name // empty' <<<"$release" | sed 's/^v//')"
  url="$(jq -r --arg re "linux_${arch}\\.${ext}\$" '[.assets.links[] | select(.name | test($re; "i")) | .url][0] // empty' <<<"$release")"
  [ -n "$url" ] || { warn "Couldn't find the latest glab package for linux_${arch}.${ext}."; return 1; }
  if [ -n "$latest" ] && have glab && glab --version 2>/dev/null | grep -qF " $latest"; then
    note "glab is already the latest version ($latest)."; return 0
  fi
  if [ "$DRY" = 1 ]; then note "[dry-run] would install glab $latest from $url"; return 0; fi
  tmp="$(mktemp -d)" && curl -fsSL --retry 4 --retry-delay 3 -o "$tmp/glab.$ext" "$url" || return 1
  case "$ext" in
    deb) $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -q "$tmp/glab.deb" ;;
    rpm) $SUDO dnf install -y -q "$tmp/glab.rpm" ;;
  esac
  local rc=$?
  rm -rf "$tmp"
  hash -r
  [ $rc -eq 0 ] && have glab
}

t_psql() {
  case "$PM" in
    apt) pm_update_once && pm_install postgresql-client ;;
    dnf) pm_install postgresql ;;
    *) need_cmds psql ;;
  esac
}

t_node() { # Node.js LTS via nvm. A system Node 22.18+ is kept if nvm isn't used.
  load_nvm
  if [ ! -s "$NVM_DIR/nvm.sh" ] && [ "$(node_new_enough)" = yes ]; then
    note "Using the system's Node.js $(node --version) (22.18+ is needed by Cloudflare's cf)."
    return 0
  fi
  if [ ! -s "$NVM_DIR/nvm.sh" ]; then
    if [ "$DRY" = 1 ]; then note "[dry-run] would install nvm $NVM_VERSION into ~/.nvm"; else
      touch "$HOME/.bashrc"
      curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$NVM_VERSION/install.sh" | bash || return 1
      load_nvm
    fi
  fi
  if [ "$DRY" = 1 ]; then note "[dry-run] would run: nvm install --lts && nvm alias default 'lts/*'"; return 0; fi
  local rc
  set +u
  nvm install --lts --no-progress && nvm alias default 'lts/*' >/dev/null
  rc=$?
  set -u
  hash -r
  # Put the default nvm Node first, so older nvm versions don't shadow it in this run.
  local def
  set +u; def="$(nvm version default 2>/dev/null)"; set -u
  [ -x "$NVM_DIR/versions/node/$def/bin/node" ] && export PATH="$NVM_DIR/versions/node/$def/bin:$PATH"
  hash -r
  if [ $rc -ne 0 ] || [ "$(node_new_enough)" != yes ]; then
    warn "Node.js isn't usable: $(node --version 2>&1 | head -2)"
    return 1
  fi
  note "Older Node.js versions nvm keeps are left alone (they may hold your own global packages)."
}

t_uv() {
  if have uv; then
    run uv self update || note "uv was installed another way (e.g. the system or pip); its own updater or package manager handles it."
  else
    if [ "$DRY" = 1 ]; then note "[dry-run] would download and run https://astral.sh/uv/install.sh"; else
      curl -LsSf https://astral.sh/uv/install.sh | sh || return 1
    fi
  fi
  find_cmd uv
}

t_cf() { # Cloudflare's cf CLI (also installed as "cloudflare")
  if [ "$(node_new_enough)" != yes ] && [ "$DRY" = 0 ]; then warn "Cloudflare's cf needs Node.js 22.18 or newer."; return 1; fi
  npm_global cf@latest && find_cmd cloudflare
}

t_claude() {
  local bin=""
  if have claude; then bin="$(command -v claude)"
  elif [ -x "$HOME/.local/bin/claude" ]; then bin="$HOME/.local/bin/claude"; fi
  if [ -z "$bin" ]; then
    note "Installing Claude Code with Anthropic's native installer."
    fetch_and_run https://claude.ai/install.sh || return 1
  elif [ -e /usr/bin/claude ] && [ "$(readlink -f "$bin")" = /usr/bin/claude ] && have dpkg && dpkg -S /usr/bin/claude 2>/dev/null | grep -q claude-code; then
    note "Claude Code came from apt; updating it with apt."
    pm_update_once && pm_install claude-code || return 1
  elif npm_has_global @anthropic-ai/claude-code && [[ "$(readlink -f "$bin")" == *node_modules* ]]; then
    note "Claude Code came from npm; updating it with npm."
    npm_global @anthropic-ai/claude-code@latest || return 1
  else
    note "Updating Claude Code ($("$bin" --version 2>/dev/null | head -1))."
    run "$bin" update </dev/null || return 1
  fi
  find_cmd claude
}

t_codex() { # keep the install method already in use; fresh installs use OpenAI's standalone installer
  local bin="" real=""
  if have codex; then bin="$(command -v codex)"; real="$(readlink -f "$bin")"; fi
  if [ -z "$bin" ]; then
    note "Installing Codex with OpenAI's official installer."
    if [ "$DRY" = 1 ]; then note "[dry-run] would download and run https://chatgpt.com/codex/install.sh"; else
      curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 sh || return 1
    fi
  elif [[ "$real" == *node_modules* ]] || head -c 40 "$real" 2>/dev/null | grep -q node; then
    note "Codex was installed with npm ($(codex --version 2>/dev/null | head -1)); updating it with npm."
    npm_global @openai/codex@latest || return 1
  else
    note "Updating Codex ($(codex --version 2>/dev/null | head -1))."
    if codex update --help >/dev/null 2>&1; then run codex update </dev/null || return 1
    elif [ "$DRY" = 1 ]; then note "[dry-run] would download and run https://chatgpt.com/codex/install.sh"; else
      curl -fsSL https://chatgpt.com/codex/install.sh | CODEX_NON_INTERACTIVE=1 sh || return 1
    fi
  fi
  find_cmd codex || return 1
  local copies
  copies="$(type -ap codex | while IFS= read -r c; do readlink -f "$c"; done | awk '!seen[$0]++')"
  if [ "$(grep -c . <<<"$copies")" -gt 1 ]; then
    warn "More than one copy of Codex is installed; PATH order decides which one runs:"
    while IFS= read -r c; do note "  $c  ($("$c" --version </dev/null 2>/dev/null | head -1))"; done <<<"$copies"
    note "Remove the older copy with whatever installed it (for example: npm uninstall -g @openai/codex)."
  fi
}

t_grok() {
  local home bin kind before="" after cur_ch="" path_status=0
  home="$(grok_home)"; bin="$home/bin/grok"
  grok_check_path "$bin" || path_status=$?
  [ "$path_status" -ne 2 ] || return 1
  kind="$(grok_classify "$home")"
  case "$kind" in
    bad:*)
      # A leftover agent-host link from an earlier channel switch can make a legacy install look mixed.
      warn "Not touching Grok: ${kind#bad:}. Check it by hand (grok --version)."
      return 1 ;;
    fresh) note "Installing Grok Build from the unified (2.x) channel." ;;
    legacy) note "Moving Grok Build from the old 1.x build to the unified (2.x) channel." ;;
    unified)
      before="$(grok_version "$bin")" && [ -n "$before" ] || return 1
      cur_ch="$(grok_cfg_channel "$home/config.toml")" || return 1
      note "Grok Build $before is on the unified channel ($cur_ch); updating in place." ;;
  esac
  if [ "$DRY" = 1 ]; then
    if [ "$kind" = unified ]; then note "[dry-run] would run: $bin update"
    elif [ "$kind" = legacy ]; then note "[dry-run] would run: $bin update --channel unified"
    else note "[dry-run] would download and run $GROK_UNIFIED_URL"; fi
    return 0
  fi
  case "$kind" in
    unified) "$bin" update </dev/null || { warn "grok update failed."; return 1; } ;;
    legacy)
      # Official switch for the legacy CLI (docs.grok.com/build/whats-new).
      if ! "$bin" update --channel unified </dev/null; then
        warn "'grok update --channel unified' failed; trying xAI's unified installer."
        fetch_and_run "$GROK_UNIFIED_URL" || return 1
      fi ;;
    fresh) fetch_and_run "$GROK_UNIFIED_URL" || return 1 ;;
  esac
  hash -r
  kind="$(grok_classify "$home")"
  if [ "$kind" != unified ]; then
    if [ "$kind" = legacy ]; then
      warn "Grok is still on the old 1.x build. xAI's docs say organization-managed teams need an admin to unify plans first."
    else
      warn "After the install, Grok is not a verified unified install (${kind#bad:})."
    fi
    return 1
  fi
  after="$(grok_version "$bin")" && [ -n "$after" ] || return 1
  if [ -n "$before" ]; then
    [ "$(grok_cfg_channel "$home/config.toml")" = "$cur_ch" ] || { warn "Grok's channel changed during the update."; return 1; }
    if [ "$(printf '%s\n%s\n' "$before" "$after" | sort -V | head -1)" != "$before" ]; then warn "Grok went from $before to $after (older). Not accepting that."; return 1; fi
  fi
  note "Grok Build $after (unified)."
  path_status=0
  grok_check_path "$bin" || path_status=$?
  [ "$path_status" -ne 2 ] || return 1
  if [ "$path_status" = 1 ]; then use_dir "$home/bin"; fi
  grok_signin_note "$bin"
  return 0
}

t_antigravity() { # the official installer exits early when agy exists, so update with "agy update"
  local bin=""
  if have agy; then bin="$(command -v agy)"
  elif [ -x "$HOME/.local/bin/agy" ]; then bin="$HOME/.local/bin/agy"; fi
  if [ -z "$bin" ]; then
    note "Installing the Antigravity CLI with Google's official installer."
    fetch_and_run https://antigravity.google/cli/install.sh || return 1
  else
    note "Updating the Antigravity CLI ($("$bin" --version 2>/dev/null </dev/null | head -1))."
    run "$bin" update </dev/null || return 1
  fi
  find_cmd agy
}

# Claude Code plugins (trusted publishers only): source | marketplace | plugin id
CC_PLUGINS=(
  "openai/codex-plugin-cc|openai-codex|codex@openai-codex"                 # OpenAI (official)
  "xai-org/grok-build-plugin-cc|xai-grok-build|grok-build@xai-grok-build"   # xAI (official)
  "trailofbits/skills|trailofbits|second-opinion@trailofbits"              # Trail of Bits
  "gemini-cli-extensions/conductor|conductor|conductor@conductor"          # Google: Conductor
)
t_claude_plugins() {
  local entry src mkt id rc=0
  if ! have claude && [ ! -x "$HOME/.local/bin/claude" ]; then
    if [ "$DRY" = 1 ]; then
      if selected claude; then note "[dry-run] Claude Code isn't installed yet; would add/update the Claude Code plugins once Claude Code is installed"
      else note "[dry-run] Claude Code isn't installed and isn't selected in this run; the plugins need Claude Code first"; fi
      for entry in "${CC_PLUGINS[@]}"; do
        IFS='|' read -r src mkt id <<<"$entry"
        note "[dry-run] would add/update Claude Code plugin $id (from $src)"
      done
      return 0
    fi
    warn "Needs Claude Code first."
    return 1
  fi
  use_dir "$HOME/.local/bin"
  for entry in "${CC_PLUGINS[@]}"; do
    IFS='|' read -r src mkt id <<<"$entry"
    if [ "$DRY" = 1 ]; then note "[dry-run] would add/update Claude Code plugin $id (from $src)"; continue; fi
    note "Plugin $id"
    claude plugin marketplace add "$src" </dev/null >/dev/null 2>&1 || true
    claude plugin marketplace update "$mkt" </dev/null >/dev/null 2>&1 || true
    if claude plugin list 2>/dev/null | grep -qF "$id"; then
      claude plugin update "$id" </dev/null || { warn "Couldn't update $id."; rc=1; }
    else
      claude plugin install "$id" </dev/null || { warn "Couldn't install $id. See:  claude plugin marketplace list"; rc=1; }
    fi
  done
  return $rc
}
v_claude_plugins() {
  claude plugin list --json 2>/dev/null | jq -r '[.[] | select(.id=="codex@openai-codex" or .id=="grok-build@xai-grok-build" or .id=="second-opinion@trailofbits" or .id=="conductor@conductor") | "\(.id | split("@")[0]) \(.version)"] | join(", ")'
}

t_agy_plugins() { # Antigravity has no plugin update command: update = reinstall from the latest source
  if ! have agy && [ ! -x "$HOME/.local/bin/agy" ]; then
    if [ "$DRY" = 1 ]; then
      if selected antigravity; then note "[dry-run] the Antigravity CLI isn't installed yet; would install/refresh the Antigravity plugin conductor (gemini-cli-extensions/conductor) once the Antigravity CLI is installed"
      else note "[dry-run] the Antigravity CLI isn't installed and isn't selected in this run; the plugin needs the Antigravity CLI first"; fi
      return 0
    fi
    warn "Needs the Antigravity CLI first."
    return 1
  fi
  use_dir "$HOME/.local/bin"
  if [ "$DRY" = 1 ]; then note "[dry-run] would install/refresh the Antigravity plugin conductor (gemini-cli-extensions/conductor)"; return 0; fi
  local name=conductor url="https://github.com/gemini-cli-extensions/conductor"
  if agy plugins list </dev/null 2>/dev/null | grep -qiw "$name"; then
    agy plugins uninstall "$name" </dev/null >/dev/null 2>&1 || true
  fi
  agy plugins install "$url" </dev/null
}
v_agy_plugins() { agy plugins list </dev/null 2>/dev/null | grep -i conductor | head -1 | tr -s ' '; }

# ======================= check mode =======================
show_check() {
  local t c v
  section "Installed versions"
  for t in git curl jq python3 gcc make shellcheck rg fd fdfind gh gcloud node npm uv cloudflare claude codex grok agy docker glab psql; do
    if have "$t"; then
      c="$(command -v "$t")"
      case "$t" in
        grok) v="$("$c" --version 2>/dev/null </dev/null | head -1)" ;;
        *) v="$("$c" --version 2>/dev/null </dev/null | head -1)" ;;
      esac
      printf '  %-11s %-40s %s\n' "$t" "$v" "$c"
    else
      printf '  %-11s %s\n' "$t" "not installed"
    fi
  done
  local home kind
  home="$(grok_home)"; kind="$(grok_classify "$home")"
  note "Grok install state: $kind (channel in config: $(grok_cfg_channel "$home/config.toml" 2>/dev/null || echo unreadable))"
  if have claude && have jq; then note "Claude Code plugins: $(v_claude_plugins)"; fi
  if have agy; then note "Antigravity plugins: $(v_agy_plugins)"; fi
}

# ======================= run =======================
if [ "$CHECK" = 1 ]; then show_check; exit 0; fi

LOG_FILE=""
finish_log() { :; }
if [ "$DRY" = 0 ] && [ "$NO_LOG" = 0 ]; then
  LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dev-tools/logs"
  if mkdir -p "$LOG_DIR" 2>/dev/null; then
    # keep the 9 most recent older logs (plus this one)
    # shellcheck disable=SC2012
    ls -1t "$LOG_DIR"/install-*.log 2>/dev/null | tail -n +10 | while IFS= read -r old; do rm -f "$old"; done
    LOG_FILE="$LOG_DIR/install-$(date +%Y%m%d-%H%M%S).log"
    exec > >(tee >(sed -u 's/\x1b\[[0-9;]*m//g' >>"$LOG_FILE")) 2>&1
    finish_log() { echo; note "A copy of everything above is saved in: $LOG_FILE"; exec 1>&3 2>&4; sleep 0.5; }
    exec 3>&1 4>&2
  fi
fi

printf '%sDev tools: install or update (Linux)%s\n' "$B" "$N"
note "$(. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME" || uname -sr), package manager: $PM$( [ "$SKIP_APT" = 1 ] && echo ' (--skip-apt)')$( [ "$DRY" = 1 ] && echo ', DRY RUN: nothing will be changed')"
[ "$(id -u)" -eq 0 ] && note "Running as root: system packages are installed directly."
use_dir "$HOME/.local/bin"
[ -d "$(grok_home)/bin" ] && use_dir "$(grok_home)/bin"

declare -A VCMD=(
  [system]="git --version" [build-tools]="gcc --version" [shellcheck]="shellcheck --version" [ripgrep]="rg --version"
  [fd]="fd --version" [gh]="gh --version" [gcloud]="gcloud --version" [node]="node --version" [uv]="uv --version"
  [cf]="cloudflare --version" [claude]="claude --version" [codex]="codex --version" [grok]="" [antigravity]="agy --version"
  [claude-plugins]="" [agy-plugins]="" [docker]="docker --version" [glab]="glab --version" [psql]="psql --version"
)
for t in "${ALL_TOOLS[@]}"; do
  if ! selected "$t"; then
    if in_list "$t" "${DEFAULT_OFF[@]}" && ! in_list "$t" ${WITH[@]+"${WITH[@]}"} && [ "${#ONLY[@]}" -eq 0 ]; then
      record "$t" skipped "off by default (add --with-$t)"
    else
      record "$t" skipped "left out"
    fi
    continue
  fi
  fn="t_${t//-/_}"
  section "$t"
  if "$fn"; then
    out=""
    case "$t" in
      claude-plugins) [ "$DRY" = 1 ] || out="$(v_claude_plugins 2>/dev/null)" ;;
      agy-plugins) [ "$DRY" = 1 ] || out="$(v_agy_plugins 2>/dev/null)" ;;
      grok) out="$("$(grok_home)/bin/grok" --version 2>/dev/null </dev/null | head -1)" ;;
      fd) out="$( { fd --version || fdfind --version; } 2>/dev/null | head -1)" ;;
      *) v="${VCMD[$t]}"; [ -z "$v" ] || out="$($v 2>/dev/null </dev/null | head -1 | tr -d '\r')" ;;
    esac
    if [ "$DRY" = 1 ]; then record "$t" planned "$out"; else printf '%s  OK %s%s\n' "$G" "$out" "$N"; record "$t" OK "$out"; fi
  else
    printf '%s  FAILED: %s (carrying on with the rest)%s\n' "$R" "$t" "$N"
    record "$t" FAILED "see the messages above"
    FAILED=$((FAILED + 1))
  fi
done

section "Summary"
for r in "${RESULTS[@]}"; do
  IFS='|' read -r name status detail <<<"$r"
  case "$status" in OK | planned) col=$G ;; FAILED) col=$R ;; *) col=$Y ;; esac
  printf '  %-15s %s%-8s%s %s\n' "$name" "$col" "$status" "$N" "$detail"
done
echo
if [ "$FAILED" -gt 0 ]; then
  warn "$FAILED item(s) failed. Fix what the messages above say, then run this again; it only redoes what's needed."
else
  [ "$DRY" = 1 ] && printf '%sDry run finished; nothing was changed.%s\n' "$G$B" "$N" || printf '%sAll done.%s\n' "$G$B" "$N"
fi
note "Open a NEW terminal so it finds all the new commands."
note "This script never signs in. If an AI CLI is signed out, sign in yourself (claude, codex login, grok login, agy)."
finish_log
[ "$FAILED" -gt 0 ] && exit 1
exit 0
