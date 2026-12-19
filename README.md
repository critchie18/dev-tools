# dev-tools

Standalone scripts that **install or update** your dev tools and AI CLIs on **Linux** and **Windows**. Run them again any time to update everything. They are safe to re-run: each step checks what is already there and only installs or updates what is needed.

| Script | Platform |
| --- | --- |
| [`install-dev-tools.sh`](install-dev-tools.sh) | Linux (apt or dnf) |
| [`install-dev-tools.ps1`](install-dev-tools.ps1) | Windows (PowerShell + winget) |

## Quick start

### Linux

```bash
curl -fsSL https://raw.githubusercontent.com/critchie18/dev-tools/main/install-dev-tools.sh | bash
```

Preview first (changes nothing):

```bash
curl -fsSL https://raw.githubusercontent.com/critchie18/dev-tools/main/install-dev-tools.sh | bash -s -- --dry-run
```

Or download, then run:

```bash
curl -fsSLO https://raw.githubusercontent.com/critchie18/dev-tools/main/install-dev-tools.sh
bash install-dev-tools.sh --help
```

### Windows

Download and run, in one PowerShell command:

```powershell
$f = Join-Path $env:TEMP 'install-dev-tools.ps1'; Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/critchie18/dev-tools/main/install-dev-tools.ps1 -OutFile $f; powershell -NoProfile -ExecutionPolicy Bypass -File $f
```

Preview first (changes nothing):

```powershell
$f = Join-Path $env:TEMP 'install-dev-tools.ps1'; Invoke-WebRequest -UseBasicParsing https://raw.githubusercontent.com/critchie18/dev-tools/main/install-dev-tools.ps1 -OutFile $f; powershell -NoProfile -ExecutionPolicy Bypass -File $f -DryRun
```

Or download the file yourself, then run it from a normal PowerShell window (not "as administrator"):

```powershell
powershell -ExecutionPolicy Bypass -File .\install-dev-tools.ps1
```

When it finishes, open a **new** terminal so it finds all the new commands.

## Tools

### Linux

**On by default:** `system` (git, curl, jq, tar, unzip, ca-certificates, gnupg, Python 3 + pip + venv), `build-tools` (gcc, g++, make), `shellcheck`, `ripgrep`, `fd`, `gh`, `gcloud`, `node` (Node.js LTS via nvm), `uv`, `cf` (Cloudflare CLI), `claude` (Claude Code), `codex` (OpenAI Codex CLI), `grok` (Grok Build, unified 2.x channel), `antigravity` (Google Antigravity CLI `agy`), `claude-plugins`, `agy-plugins`.

**Off by default** (add with `--with-<name>`): `docker`, `glab`, `psql`.

### Windows

**On by default:** `git`, `node`, `python`, `jq`, `ripgrep`, `fd`, `gh`, `uv`, `gcloud`, `pwsh` (PowerShell 7), `curl`, `cf` (Cloudflare CLI), `claude` (Claude Code), `codex` (OpenAI Codex CLI), `grok` (Grok Build, unified 2.x), `antigravity` (Google Antigravity CLI `agy`), `claude-desktop`, `github-desktop`, `claude-plugins`, `agy-plugins`.

**Off by default** (add with `-With <name>`): `docker` (Docker Desktop, needs WSL 2), `glab`, `psql`.

## Options

| Linux | Windows | What it does |
| --- | --- | --- |
| `--dry-run` (`-n`) | `-DryRun` | Show what would be done; change nothing |
| `--check` | `-Check` | Only show installed versions and the Grok channel; change nothing |
| `--no-<name>` | `-No <name>` | Leave a tool out for this run |
| `--with-<name>` | `-With <name>` | Include a tool that is off by default |
| `--only=<a,b>` | `-Only <a,b>` | Only these tools |
| `--no-plugins` | `-NoPlugins` | Leave out `claude-plugins` and `agy-plugins` |
| `--skip-apt` | n/a | Don't use apt/dnf or sudo (system packages are only checked) |
| `--no-log` | `-NoLog` | Don't write a log file |
| `--help` | `-Help` | Show help |

Windows also accepts the Linux-style options (`--dry-run`, `--no-gcloud`, `--with-glab`, `--only=claude,codex`, and so on).

Examples:

```bash
bash install-dev-tools.sh --check
bash install-dev-tools.sh --with-glab --no-gcloud
bash install-dev-tools.sh --only=claude,codex,grok,antigravity
```

```powershell
powershell -ExecutionPolicy Bypass -File .\install-dev-tools.ps1 -Check
powershell -ExecutionPolicy Bypass -File .\install-dev-tools.ps1 -With glab -No gcloud,claude-desktop
powershell -ExecutionPolicy Bypass -File .\install-dev-tools.ps1 -Only claude,codex,grok,antigravity
```

## Safety

- **Idempotent.** Safe to re-run any time; it only installs or updates what is needed.
- **Never signs in or out** of anything. If an AI CLI is signed out, the script tells you so you can sign in yourself.
- **Never reads or changes credential files.**
- **Never installs or enrolls Cloudflare WARP.**
- **Never changes the Windows execution policy.** `-ExecutionPolicy Bypass` on the command line applies only to that one run.
- `--dry-run` / `-DryRun` shows every planned action without changing anything.
