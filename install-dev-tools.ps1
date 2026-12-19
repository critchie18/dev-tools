<#
.SYNOPSIS
  Dev tools installer for Windows: installs OR updates every dev tool and AI CLI.

.DESCRIPTION
  Run in PowerShell (a normal window, not "as administrator"):
    powershell -ExecutionPolicy Bypass -File .\install-dev-tools.ps1 [options]

  Run it again any time to update everything. Safe to re-run: each step checks
  what is already there and only installs or updates what is needed.
  It never signs in or out of anything, never reads or changes credential files,
  and never installs or enrolls Cloudflare WARP.

  Tools (on by default):
    git             Git for Windows            (winget Git.Git)
    node            Node.js LTS                (winget OpenJS.NodeJS.LTS)
    python          Python 3.15 (or 3.14)      (winget Python.Python.3.15)
    jq              jq                         (winget jqlang.jq)
    ripgrep         rg                         (winget BurntSushi.ripgrep.MSVC)
    fd              fast file finder           (winget sharkdp.fd)
    gh              GitHub CLI                 (winget GitHub.cli)
    uv              uv                         (winget astral-sh.uv)
    gcloud          Google Cloud CLI           (winget Google.CloudSDK)
    pwsh            PowerShell 7               (winget Microsoft.PowerShell)
    curl            built into Windows; installed only if missing
    cf              Cloudflare CLI             (npm cf@latest; needs Node.js 22.18+)
    claude          Claude Code                (Anthropic: irm https://claude.ai/install.ps1 | iex, or "claude update")
    codex           OpenAI Codex CLI           (updated the way it was installed; fresh = irm https://chatgpt.com/codex/install.ps1 | iex)
    grok            Grok Build, unified 2.x    (xAI: irm https://x.ai/cli/unified/install.ps1 | iex, or "grok update")
    antigravity     Google Antigravity CLI agy (irm https://antigravity.google/cli/install.ps1 | iex, or "agy update")
    claude-desktop  Claude Desktop app         (winget Anthropic.Claude)
    github-desktop  GitHub Desktop             (winget GitHub.GitHubDesktop)
    claude-plugins  Claude Code plugins: Codex, Grok Build, second-opinion, Conductor
    agy-plugins     Antigravity plugin: Conductor
  Off by default (add with -With <name>):
    docker          Docker Desktop (needs WSL 2)
    glab            GitLab CLI                 (winget GLab.GLab)
    psql            PostgreSQL command-line tools only, no server

.PARAMETER DryRun
  Show what would be done; change nothing. (--dry-run also works.)
.PARAMETER Check
  Only show installed versions and the Grok channel; change nothing. (--check also works.)
.PARAMETER No
  Leave tools out for this run, e.g. -No gcloud,claude-desktop  (--no-<name> also works.)
.PARAMETER With
  Include tools that are off by default, e.g. -With glab  (--with-<name> also works.)
.PARAMETER Only
  Only these tools, e.g. -Only claude,codex,grok,antigravity
.PARAMETER NoPlugins
  Leave out claude-plugins and agy-plugins.
.PARAMETER NoLog
  Don't write a log file.
.PARAMETER Help
  Show this help. (--help also works.)
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$Check,
    [string[]]$No = @(),
    [string[]]$With = @(),
    [string[]]$Only = @(),
    [switch]$NoPlugins,
    [switch]$NoLog,
    [switch]$Help,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest = @()
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

# Also accept the --style options used on Linux.
foreach ($a in $Rest) {
    $o = "$a".Trim().ToLower()
    if ($o -match '^--?(dry-run|dryrun|n)$') { $DryRun = $true }
    elseif ($o -eq '--check') { $Check = $true }
    elseif ($o -match '^--?no-plugins$') { $NoPlugins = $true }
    elseif ($o -match '^--?no-log$') { $NoLog = $true }
    elseif ($o -match '^--?no-(.+)$') { $No += $Matches[1] }
    elseif ($o -match '^--?with-(.+)$') { $With += $Matches[1] }
    elseif ($o -match '^--?only=(.+)$') { $Only += $Matches[1] }
    elseif ($o -match '^(--?help|-h|/\?)$') { $Help = $true }
    else { Write-Host "Unknown option: $a (try -Help)" -ForegroundColor Red; exit 2 }
}
if ($Help) { Get-Help $PSCommandPath -Detailed | Out-String | Write-Host; exit 0 }

$AllTools = @('git', 'node', 'python', 'jq', 'ripgrep', 'fd', 'gh', 'uv', 'gcloud', 'pwsh', 'curl', 'cf',
    'claude', 'codex', 'grok', 'antigravity', 'claude-desktop', 'github-desktop', 'claude-plugins', 'agy-plugins',
    'docker', 'glab', 'psql')
$DefaultOff = @('docker', 'glab', 'psql')
$WingetIds = @{
    'git' = 'Git.Git'; 'node' = 'OpenJS.NodeJS.LTS'; 'jq' = 'jqlang.jq'; 'ripgrep' = 'BurntSushi.ripgrep.MSVC'
    'fd' = 'sharkdp.fd'; 'gh' = 'GitHub.cli'; 'uv' = 'astral-sh.uv'; 'gcloud' = 'Google.CloudSDK'
    'pwsh' = 'Microsoft.PowerShell'; 'claude-desktop' = 'Anthropic.Claude'; 'github-desktop' = 'GitHub.GitHubDesktop'
    'docker' = 'Docker.DockerDesktop'; 'glab' = 'GLab.GLab'
}
$GrokUnifiedUrl = 'https://x.ai/cli/unified/install.ps1'

function Resolve-ToolName($n) {
    switch ("$n".Trim().ToLower()) {
        'rg' { 'ripgrep' } 'agy' { 'antigravity' } 'gemini' { 'antigravity' } 'claude-code' { 'claude' }
        'cloudflare' { 'cf' } 'gitlab' { 'glab' } 'postgres' { 'psql' } 'postgresql' { 'psql' }
        'powershell' { 'pwsh' } 'plugins' { 'claude-plugins' }
        default { "$n".Trim().ToLower() }
    }
}
function Split-Names($list) { @($list | ForEach-Object { "$_" -split ',' } | Where-Object { $_ } | ForEach-Object { Resolve-ToolName $_ }) }
$No = @(Split-Names $No); $With = @(Split-Names $With); $Only = @(Split-Names $Only)
if ($NoPlugins) { $No += @('claude-plugins', 'agy-plugins') }
foreach ($n in @($No + $With + $Only)) {
    if ($AllTools -notcontains $n) { Write-Host "Unknown tool name: '$n' (try -Help)" -ForegroundColor Red; exit 2 }
}
function Test-Selected($t) {
    if ($Only.Count -gt 0) { if ($Only -notcontains $t) { return $false } }
    elseif (($DefaultOff -contains $t) -and ($With -notcontains $t)) { return $false }
    if ($No -contains $t) { return $false }
    return $true
}

$script:Results = New-Object System.Collections.ArrayList
$script:Failed = 0
function Write-Section($text) { Write-Host ''; Write-Host "== $text ==" -ForegroundColor Cyan }
function Write-Note($text) { Write-Host "  $text" }
function Write-Warn($text) { Write-Host "  ! $text" -ForegroundColor Yellow }
function Write-Plan($text) { Write-Host "  [dry-run] would $text" }
function Add-Result($name, $status, $detail) { [void]$script:Results.Add([pscustomobject]@{ Name = $name; Status = $status; Detail = $detail }) }

# Finds a real program (.exe/.cmd), never a .ps1, so script policies can't block it.
function Get-Program($name) {
    $c = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    return $null
}
function Test-Program($name) { return [bool](Get-Program $name) }
function Get-Version($name) {
    $exe = Get-Program $name
    if (-not $exe) { return '' }
    try { return ((& $exe --version 2>$null | Select-Object -First 1) -as [string]) } catch { return '' }
}

$IsWindowsOS = ($env:OS -eq 'Windows_NT')
# Reloads PATH so programs installed a moment ago can be found in this window.
function Update-SessionPath {
    if ($DryRun -or -not $IsWindowsOS) { return }
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $seen = @{}; $parts = New-Object System.Collections.ArrayList
    foreach ($p in (($machine + ';' + $user + ';' + $env:Path) -split ';')) {
        $t = $p.Trim()
        if ($t -and -not $seen.ContainsKey($t.ToLower())) { $seen[$t.ToLower()] = $true; [void]$parts.Add($t) }
    }
    $env:Path = ($parts -join ';')
}
function Test-SavedPath($dir) {
    $saved = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
    foreach ($p in ($saved -split ';')) {
        $t = [Environment]::ExpandEnvironmentVariables($p.Trim()).TrimEnd('\')
        if ($t -and $t -ieq $dir.TrimEnd('\')) { return $true }
    }
    return $false
}
# Adds a folder to your PATH permanently (for new windows) and right now.
function Add-UserPath($dir, [switch]$Prepend) {
    if (-not (Test-Path $dir)) { return }
    if (Test-SavedPath $dir) { return }
    if ($DryRun) { Write-Plan "add $dir to your user PATH"; return }
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (-not $user) { $user = '' }
    if ($Prepend) { $newPath = ($dir + ';' + $user).TrimEnd(';') } else { $newPath = ($user.TrimEnd(';') + ';' + $dir).TrimStart(';') }
    [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
    Write-Note "Added $dir to your PATH (for new windows)."
    Update-SessionPath
}
function Find-Program($name) {
    Update-SessionPath
    $found = Get-Program $name
    if ($found) {
        $dir = Split-Path $found -Parent
        if (-not (Test-SavedPath $dir)) { Add-UserPath $dir }
        return $true
    }
    $candidates = @(
        (Join-Path $HOME '.local\bin'),
        (Join-Path $HOME ".$name\bin"),
        (Join-Path $env:LOCALAPPDATA "Programs\$name"),
        (Join-Path $env:LOCALAPPDATA "Programs\$name\bin"),
        (Join-Path $env:LOCALAPPDATA "$name\bin"),
        (Join-Path $env:APPDATA 'npm')
    )
    foreach ($d in $candidates) {
        if (-not $d -or -not (Test-Path $d)) { continue }
        foreach ($ext in @('.exe', '.cmd', '.bat')) {
            if (Test-Path (Join-Path $d "$name$ext")) { Add-UserPath $d; return ($DryRun -or (Test-Program $name)) }
        }
    }
    if ($DryRun) { Write-Note "[dry-run] $name isn't installed yet."; return $true }
    Write-Warn "The installer finished, but the '$name' command can't be found. Open a new window and run this again."
    return $false
}

# winget: install, or upgrade if already installed.
function Invoke-Winget($id, $override) {
    if ($DryRun -and -not (Test-Program 'winget')) { Write-Plan "run: winget install/upgrade --id $id --exact"; return $true }
    if ($DryRun) {
        $listed = (& winget list --id $id --exact --source winget --accept-source-agreements --disable-interactivity 2>$null) | Out-String
        if ($listed -match [regex]::Escape($id)) { Write-Plan "run: winget upgrade --id $id --exact (already installed)" }
        else { Write-Plan "run: winget install --id $id --exact" }
        return $true
    }
    $common = @('--id', $id, '--exact', '--source', 'winget', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    if ($override) { $common += @('--override', $override) }
    $listed = (& winget list --id $id --exact --source winget --accept-source-agreements --disable-interactivity 2>$null) | Out-String
    if ($listed -match [regex]::Escape($id)) {
        Write-Note 'Already installed; checking for an update...'
        & winget upgrade @common | Out-Host
    } else {
        Write-Note "Installing $id ..."
        & winget install @common | Out-Host
    }
    $code = $LASTEXITCODE
    # 0 = done; -1978335189 = no update available; -1978335135 = already installed; 3010/1641 = restart needed later
    $okCodes = @(0, -1978335189, -1978335135, 3010, 1641)
    Update-SessionPath
    if ($okCodes -contains $code) { return $true }
    Write-Warn "winget exit code $code for $id"
    return $false
}

# Runs a vendor's official PowerShell installer in a separate PowerShell, so it can't close this window.
function Invoke-VendorInstaller($url, $envPrefix = '') {
    if ($DryRun) { Write-Plan "download and run: $url"; return $true }
    $cmd = "[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12; `$ProgressPreference='SilentlyContinue'; $envPrefix irm '$url' | iex"
    $ps = 'powershell.exe'
    if ($PSVersionTable.PSEdition -eq 'Core') { $ps = Join-Path $PSHOME 'pwsh.exe' }
    & $ps -NoProfile -ExecutionPolicy Bypass -Command $cmd | Out-Host
    $code = $LASTEXITCODE
    Update-SessionPath
    if ($code -ne 0) { Write-Warn "The installer from $url ended with code $code"; return $false }
    return $true
}

function Invoke-Npm {
    $npm = Get-Program 'npm'
    if (-not $npm) {
        if ($DryRun) { Write-Plan "run: npm $($args -join ' ') (needs Node.js)"; return $true }
        Write-Warn 'Needs Node.js first (open a new window and run this again if Node.js was just installed).'; return $false
    }
    if ($DryRun) { Write-Plan "run: npm $($args -join ' ')"; return $true }
    & $npm @args --no-audit --no-fund --no-update-notifier --loglevel=error | Out-Host
    Update-SessionPath
    return ($LASTEXITCODE -eq 0)
}
function Test-NpmGlobal($pkg) {
    $npm = Get-Program 'npm'
    if (-not $npm) { return $false }
    return (((& $npm ls -g --depth=0 2>$null) | Out-String) -match [regex]::Escape($pkg))
}

# ---------- individual tools ----------
function Install-Python {
    if ($DryRun) { Write-Plan 'run: winget install/upgrade Python.Python.3.15 (or 3.14 if unavailable)'; return $true }
    $ok = Invoke-Winget 'Python.Python.3.15'
    if (-not $ok) { Write-Note 'Trying Python 3.14 instead...'; $ok = Invoke-Winget 'Python.Python.3.14' }
    if (-not $ok) { return $false }
    # Make "python" mean this Python (not the Microsoft Store shortcut or an older copy).
    foreach ($v in @('315', '314')) {
        foreach ($d in @((Join-Path $env:LOCALAPPDATA "Programs\Python\Python$v"), (Join-Path $env:ProgramFiles "Python$v"))) {
            if (Test-Path (Join-Path $d 'python.exe')) {
                Add-UserPath (Join-Path $d 'Scripts') -Prepend
                Add-UserPath $d -Prepend
                Write-Note "Python is in $d"
                return $true
            }
        }
    }
    Write-Warn 'Python was installed, but its folder was not where expected; "py" still works.'
    return $true
}
function Install-Curl { if (Test-Program 'curl') { Write-Note 'curl is built into Windows.'; return $true } return (Invoke-Winget 'cURL.cURL') }
function Install-Docker {
    Write-Note 'Docker Desktop needs Windows Subsystem for Linux (WSL 2); it sets that up the first time you open it, and Windows may ask you to restart.'
    return (Invoke-Winget 'Docker.DockerDesktop')
}
function Install-Psql {
    $override = '--mode unattended --unattendedmodeui none --disable-components server,pgAdmin,stackbuilder'
    $ok = $false
    foreach ($ver in @('18', '17')) {
        if (Invoke-Winget "PostgreSQL.PostgreSQL.$ver" $override) { $ok = $true; break }
        if ($ver -eq '18') { Write-Note 'Trying PostgreSQL 17 instead...' }
    }
    if (-not $ok) { return $false }
    if ($DryRun) { return $true }
    foreach ($ver in @('18', '17')) {
        $bin = Join-Path $env:ProgramFiles "PostgreSQL\$ver\bin"
        if (Test-Path (Join-Path $bin 'psql.exe')) { Add-UserPath $bin; break }
    }
    return (Find-Program 'psql')
}
function Install-Cf {
    if (-not (Invoke-Npm install -g 'cf@latest')) { return $false }
    return (Find-Program 'cloudflare')
}
function Install-Claude {
    $exe = Get-Program 'claude'
    if (-not $exe) {
        $native = Join-Path $HOME '.local\bin\claude.exe'
        if (Test-Path $native) { $exe = $native }
    }
    if (-not $exe) {
        Write-Note "Installing Claude Code with Anthropic's native installer."
        if (-not (Invoke-VendorInstaller 'https://claude.ai/install.ps1')) { return $false }
    } elseif ((Test-NpmGlobal '@anthropic-ai/claude-code') -and $exe -match 'node_modules|\\npm\\') {
        Write-Note 'Claude Code came from npm; updating it with npm.'
        if (-not (Invoke-Npm install -g '@anthropic-ai/claude-code@latest')) { return $false }
    } else {
        Write-Note "Updating Claude Code ($(Get-Version 'claude'))."
        if ($DryRun) { Write-Plan 'run: claude update' }
        else { & $exe update | Out-Host; if ($LASTEXITCODE -ne 0) { return $false } }
    }
    return (Find-Program 'claude')
}
function Install-Codex {
    # Keep whichever install method is already in use, so no second copy appears.
    $exe = Get-Program 'codex'
    if (-not $exe) {
        Write-Note "Installing Codex with OpenAI's official Windows installer."
        if (-not (Invoke-VendorInstaller 'https://chatgpt.com/codex/install.ps1' "`$env:CODEX_NON_INTERACTIVE='1';")) { return $false }
    } elseif (($exe -match 'node_modules|\\npm\\|\\.bun\\') -or ((Test-NpmGlobal '@openai/codex') -and $exe -notmatch 'OpenAI\\Codex|packages\\standalone')) {
        Write-Note "Codex was installed with npm ($(Get-Version 'codex')); updating it with npm."
        if (-not (Invoke-Npm install -g '@openai/codex@latest')) { return $false }
    } else {
        Write-Note "Codex was installed with OpenAI's Windows installer ($(Get-Version 'codex')); updating it the same way."
        if (-not (Invoke-VendorInstaller 'https://chatgpt.com/codex/install.ps1' "`$env:CODEX_NON_INTERACTIVE='1';")) { return $false }
    }
    if (-not (Find-Program 'codex')) { return $false }
    $all = @(Get-Command codex -All -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object { $_.Source } | Where-Object { $_ -notmatch '\.ps1$' })
    $dirs = @($all | ForEach-Object { Split-Path $_ -Parent } | Select-Object -Unique)
    if ($dirs.Count -gt 1) {
        Write-Warn "More than one copy of Codex is installed; PATH order decides which one runs: $($dirs -join '; ')"
        Write-Note 'Remove the older copy with whatever installed it (Settings > Apps, or: npm uninstall -g @openai/codex).'
    }
    return $true
}
function Install-Antigravity {
    # Google's installer exits early when agy is already there, so update an existing one with "agy update".
    $exe = Get-Program 'agy'
    if (-not $exe) {
        $p = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'
        if (Test-Path $p) { $exe = $p }
    }
    if (-not $exe) {
        Write-Note "Installing the Antigravity CLI with Google's official installer."
        if (-not (Invoke-VendorInstaller 'https://antigravity.google/cli/install.ps1')) { return $false }
    } else {
        Write-Note 'Updating the Antigravity CLI.'
        if ($DryRun) { Write-Plan 'run: agy update' }
        else { & $exe update | Out-Host; if ($LASTEXITCODE -ne 0) { return $false } }
    }
    return (Find-Program 'agy')
}

# ---------- Grok Build: unified 2.x channel only ----------
function Get-GrokHome {
    if ($env:GROK_HOME) { return [IO.Path]::GetFullPath($env:GROK_HOME) }
    $profileDir = if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME }
    return (Join-Path $profileDir '.grok')
}
# Returns @{ Kind = unified|legacy|fresh|bad; Channel; Version; Why }
function Get-GrokState($grokHome) {
    $bin = Join-Path $grokHome 'bin'
    $exe = Join-Path $bin 'grok.exe'
    $hostExe = Join-Path $bin 'agent-host.exe'
    $versionFile = Join-Path $bin 'agent-host.version'
    $switchFile = Join-Path $grokHome 'channel-switch.json'
    $configFile = Join-Path $grokHome 'config.toml'
    try {
        $config = ''
        if (Test-Path -LiteralPath $configFile) { $config = Get-Content -LiteralPath $configFile -Raw -ErrorAction Stop }
        $channel = ''; $inCli = $false; $seenChannel = $false
        foreach ($line in ($config -split '\r?\n')) {
            if ($line -match '^\s*\[') { $inCli = $line -cmatch '^\s*\[cli\]\s*(#.*)?$' }
            if ($inCli -and $line -cmatch '^\s*channel\s*=') {
                if ($seenChannel -or $line -cnotmatch '^\s*channel\s*=\s*(?:"([\w-]+)"|''([\w-]+)'')\s*(#.*)?$') { throw 'config.toml has an invalid or duplicate channel.' }
                $channel = $Matches[1] + $Matches[2]
                $seenChannel = $true
            }
        }
        $hasSwitch = Test-Path -LiteralPath $switchFile
        $hasHost = Test-Path -LiteralPath $hostExe
        $hasVersion = Test-Path -LiteralPath $versionFile
        if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
            if ($channel -or $hasSwitch -or $hasHost -or $hasVersion -or $config -cmatch '(?m)^\s*\[cli\.channels\.unified') { throw 'channel or switch markers without a managed executable.' }
            return @{ Kind = 'fresh' }
        }
        $hash = (Get-FileHash -LiteralPath $exe -ErrorAction Stop).Hash
        $isUnified = $channel -cin @('unified', 'unified-alpha', 'unified-stable')
        if ($isUnified) {
            $table = '(?m)^\s*\[cli\.channels\.' + [regex]::Escape($channel) + '\][ \t]*(?:#.*)?\r?$'
            if (-not ($hasSwitch -and $hasHost -and $hasVersion) -or $config -cnotmatch $table) { throw 'the unified installation is missing channel or binary evidence.' }
            $record = Get-Content -LiteralPath $switchFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            if ($record.binary -cne 'agent-host' -or $record.channel -cne $channel -or $hash -ne (Get-FileHash -LiteralPath $hostExe -ErrorAction Stop).Hash) {
                throw 'the unified switch record, channel or executable does not match.'
            }
        } else {
            if ($hasSwitch -or $hasHost -or $hasVersion -or $channel -cnotin @('', 'stable', 'alpha')) { throw 'conflicting or unsupported channel evidence.' }
            $downloads = Join-Path $grokHome 'downloads'
            $legacy = Get-ChildItem -LiteralPath $downloads -Filter 'grok-*.exe' -File -ErrorAction SilentlyContinue |
                Where-Object { (Get-FileHash -LiteralPath $_.FullName -ErrorAction Stop).Hash -eq $hash } | Select-Object -First 1
            if (-not $legacy) { throw 'grok.exe does not match a managed legacy executable.' }
        }
        $output = (& $exe --version | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or $output -notmatch '(?<![\w.])\d+\.\d+\.\d+(?![\d.])') { throw 'grok --version did not report an X.Y.Z version.' }
        $version = $Matches[0]
        if ($isUnified) {
            $reported = (Get-Content -LiteralPath $versionFile -Raw -ErrorAction Stop).Trim()
            if ($reported -notmatch '^(\d+\.\d+\.\d+)(?:-[0-9A-Za-z.-]+)?$' -or $Matches[1] -ne $version) { throw 'grok --version does not match bin\agent-host.version.' }
            return @{ Kind = 'unified'; Channel = $channel; Version = [version]$version }
        }
        if (([version]$version).Major -ne 1) { throw "the legacy layout reported version $version." }
        return @{ Kind = 'legacy'; Version = [version]$version }
    } catch {
        return @{ Kind = 'bad'; Why = $_.Exception.Message }
    }
}
function Test-GrokCommand($exe) { # $true = grok resolves to the managed exe; $false = not found; throws if shadowed
    $active = Get-Command grok -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $active) { return $false }
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { return $false } # Grok isn't installed (yet)
    $target = if ($active.CommandType -eq 'Alias') { $active.ResolvedCommand } else { $active }
    if ($target -and $target.CommandType -eq 'Application') {
        $item = Get-Item -LiteralPath $target.Source -ErrorAction SilentlyContinue
        if ($item) {
            $full = $item.FullName
            if ($item.LinkType -eq 'SymbolicLink') {
                $linkTarget = @($item.Target)[0]
                if (-not [IO.Path]::IsPathRooted($linkTarget)) { $linkTarget = Join-Path $item.DirectoryName $linkTarget }
                $full = [IO.Path]::GetFullPath($linkTarget)
            }
            if (($full -ieq $exe) -and (Test-Path -LiteralPath $exe -PathType Leaf)) { return $true }
            # a copy of the managed binary elsewhere on PATH is fine too
            if ((Test-Path -LiteralPath $exe) -and (Test-Path -LiteralPath $full) -and
                ((Get-FileHash -LiteralPath $full).Hash -eq (Get-FileHash -LiteralPath $exe).Hash)) { return $true }
        }
    }
    throw "Another 'grok' command ($($active.Definition)) shadows $exe. Remove it or reorder PATH."
}
function Write-GrokSignIn($exe) { # read-only status; never logs in or out
    $process = New-Object Diagnostics.Process
    try {
        $process.StartInfo.FileName = $exe
        $process.StartInfo.Arguments = 'models'
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.RedirectStandardInput = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        [void]$process.Start()
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(20000)) { $process.Kill(); throw 'timeout' }
        if (-not [Threading.Tasks.Task]::WaitAll(@($stdout, $stderr), 1000)) { throw 'timeout' }
        $output = $stdout.Result + "`n" + $stderr.Result
        if ($output -match 'not (authenticated|signed in|logged in)|please (log|sign) ?in|run .?grok login') {
            Write-Note 'Grok is installed but signed out. Sign in yourself when convenient: run  grok login'
        }
    } catch { } finally { $process.Dispose() }
}
function Install-Grok {
    $grokHome = Get-GrokHome
    $bin = Join-Path $grokHome 'bin'
    $exe = Join-Path $bin 'grok.exe'
    Update-SessionPath
    try { [void](Test-GrokCommand $exe) } catch { Write-Warn $_.Exception.Message; return $false }
    $before = Get-GrokState $grokHome
    switch ($before.Kind) {
        'bad' { Write-Warn "Not touching Grok: $($before.Why) Check it by hand (grok --version)."; return $false }
        'fresh' { Write-Note 'Installing Grok Build from the unified (2.x) channel.' }
        'legacy' { Write-Note "Moving Grok Build $($before.Version) from the old 1.x build to the unified (2.x) channel." }
        'unified' { Write-Note "Grok Build $($before.Version) is on the unified channel ($($before.Channel)); updating in place." }
    }
    if ($DryRun) {
        if ($before.Kind -eq 'unified') { Write-Plan 'run: grok update' }
        elseif ($before.Kind -eq 'legacy') { Write-Plan "run: grok update --channel unified (fallback: $GrokUnifiedUrl)" }
        else { Write-Plan "download and run: $GrokUnifiedUrl" }
        return $true
    }
    if ($before.Kind -eq 'unified') {
        & $exe update | Out-Host
        if ($LASTEXITCODE -ne 0) { Write-Warn 'grok update failed.'; return $false }
    } elseif ($before.Kind -eq 'legacy') {
        # Official switch for the legacy CLI.
        & $exe update --channel unified | Out-Host
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "'grok update --channel unified' failed; trying xAI's unified installer."
            if (-not (Invoke-VendorInstaller $GrokUnifiedUrl)) { return $false }
        }
    } else {
        if (-not (Invoke-VendorInstaller $GrokUnifiedUrl)) { return $false }
    }
    $after = Get-GrokState $grokHome
    if ($after.Kind -ne 'unified') {
        if ($after.Kind -eq 'legacy') { Write-Warn "Grok is still on the old 1.x build. xAI's docs say organization-managed teams need an admin to unify plans first." }
        else { Write-Warn "After the install, Grok is not a verified unified install ($($after.Why))." }
        return $false
    }
    if ($before.Kind -eq 'unified' -and ($after.Channel -cne $before.Channel -or $after.Version -lt $before.Version)) {
        Write-Warn "Grok changed from $($before.Channel) $($before.Version) to $($after.Channel) $($after.Version) during the update."
        return $false
    }
    Write-Note "Grok Build $($after.Version) (unified)."
    Update-SessionPath
    try { if (-not (Test-GrokCommand $exe)) { Add-UserPath $bin } } catch { Write-Warn $_.Exception.Message; return $false }
    Write-GrokSignIn $exe
    return $true
}

# ---------- plugins ----------
$CcPlugins = @(
    @{ Source = 'openai/codex-plugin-cc'; Market = 'openai-codex'; Id = 'codex@openai-codex' }                # OpenAI (official)
    @{ Source = 'xai-org/grok-build-plugin-cc'; Market = 'xai-grok-build'; Id = 'grok-build@xai-grok-build' } # xAI (official)
    @{ Source = 'trailofbits/skills'; Market = 'trailofbits'; Id = 'second-opinion@trailofbits' }             # Trail of Bits
    @{ Source = 'gemini-cli-extensions/conductor'; Market = 'conductor'; Id = 'conductor@conductor' }         # Google: Conductor
)
function Install-CcPlugins {
    $claude = Get-Program 'claude'
    if (-not $claude) { $claude = Join-Path $HOME '.local\bin\claude.exe'; if (-not (Test-Path $claude)) { $claude = $null } }
    if (-not $claude) {
        if ($DryRun) {
            if (Test-Selected 'claude') { Write-Note "[dry-run] Claude Code isn't installed yet; would add/update the Claude Code plugins once Claude Code is installed" }
            else { Write-Note "[dry-run] Claude Code isn't installed and isn't selected in this run; the plugins need Claude Code first" }
            foreach ($pl in $CcPlugins) { Write-Plan "add/update Claude Code plugin $($pl.Id) (from $($pl.Source))" }
            return $true
        }
        Write-Warn 'Needs Claude Code first.'; return $false
    }
    $installed = ''
    if (-not $DryRun) { $installed = (& $claude plugin list 2>$null) | Out-String }
    $allOk = $true
    foreach ($pl in $CcPlugins) {
        if ($DryRun) { Write-Plan "add/update Claude Code plugin $($pl.Id) (from $($pl.Source))"; continue }
        Write-Note "Plugin $($pl.Id)"
        [void](& $claude plugin marketplace add $pl.Source 2>&1)
        [void](& $claude plugin marketplace update $pl.Market 2>&1)
        if ($installed -match [regex]::Escape($pl.Id)) { & $claude plugin update $pl.Id | Out-Host }
        else { & $claude plugin install $pl.Id | Out-Host }
        if ($LASTEXITCODE -ne 0) { Write-Warn "Couldn't install or update $($pl.Id). See:  claude plugin marketplace list"; $allOk = $false }
    }
    return $allOk
}
function Install-AgyPlugins {
    # Antigravity has no plugin update command: update = reinstall from the latest source.
    $agy = Get-Program 'agy'
    if (-not $agy) { $agy = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.exe'; if (-not (Test-Path $agy)) { $agy = $null } }
    if (-not $agy) {
        if ($DryRun) {
            if (Test-Selected 'antigravity') { Write-Note "[dry-run] the Antigravity CLI isn't installed yet; would install/refresh the Antigravity plugin conductor (gemini-cli-extensions/conductor) once the Antigravity CLI is installed" }
            else { Write-Note "[dry-run] the Antigravity CLI isn't installed and isn't selected in this run; the plugin needs the Antigravity CLI first" }
            return $true
        }
        Write-Warn 'Needs the Antigravity CLI first.'; return $false
    }
    if ($DryRun) { Write-Plan 'install/refresh the Antigravity plugin conductor (gemini-cli-extensions/conductor)'; return $true }
    $name = 'conductor'
    $listed = (& $agy plugins list 2>$null) | Out-String
    if ($listed -match ('\b' + $name + '\b')) { & $agy plugins uninstall $name 2>$null | Out-Host }
    & $agy plugins install 'https://github.com/gemini-cli-extensions/conductor' | Out-Host
    return ($LASTEXITCODE -eq 0)
}

# ---------- check mode ----------
if ($Check) {
    Write-Section 'Installed versions'
    foreach ($n in @('git', 'node', 'npm', 'python', 'py', 'jq', 'rg', 'fd', 'gh', 'uv', 'gcloud', 'pwsh', 'curl', 'cloudflare',
            'claude', 'codex', 'grok', 'agy', 'docker', 'glab', 'psql')) {
        $exe = Get-Program $n
        if ($exe) { Write-Host ('  {0,-11} {1,-45} {2}' -f $n, (Get-Version $n), $exe) } else { Write-Host ('  {0,-11} {1}' -f $n, 'not installed') }
    }
    $st = Get-GrokState (Get-GrokHome)
    Write-Note ("Grok install state: {0}{1}" -f $st.Kind, $(if ($st.Why) { " ($($st.Why))" } else { '' }))
    exit 0
}

# ---------- log ----------
$transcribing = $false
$logFile = ''
if (-not $DryRun -and -not $NoLog) {
    try {
        $logDir = Join-Path $env:LOCALAPPDATA 'dev-tools\logs'
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        Get-ChildItem $logDir -Filter 'install-*.log' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending |
            Select-Object -Skip 9 | Remove-Item -Force -ErrorAction SilentlyContinue
        $logFile = Join-Path $logDir ('install-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
        Start-Transcript -Path $logFile -Force | Out-Null
        $transcribing = $true
    } catch { }
}

Write-Host 'Dev tools: install or update (Windows)' -ForegroundColor Cyan
Write-Note ("Windows {0}, PowerShell {1}{2}" -f [Environment]::OSVersion.Version, $PSVersionTable.PSVersion, $(if ($DryRun) { ', DRY RUN: nothing will be changed' } else { '' }))
if (-not (Test-Program 'winget')) {
    if ($DryRun) { Write-Warn '[dry-run] winget is not on this machine (fine on Linux; on Windows install "App Installer" from the Microsoft Store).' }
    else {
        Write-Warn 'This needs "App Installer" (winget) from Microsoft. It comes with Windows 10 and 11, but may need an update:'
        Write-Note 'Open the Microsoft Store, search for "App Installer", click Update (or Get), then run this again.'
        if ($transcribing) { try { Stop-Transcript | Out-Null } catch { } }
        exit 1
    }
}
if (-not $DryRun) { Write-Note 'Some installers ask "Do you want to allow this app to make changes?". Click Yes.' }

foreach ($t in $AllTools) {
    if (-not (Test-Selected $t)) {
        if (($DefaultOff -contains $t) -and ($With -notcontains $t) -and $Only.Count -eq 0) { Add-Result $t 'skipped' "off by default (add -With $t)" }
        else { Add-Result $t 'skipped' 'left out' }
        continue
    }
    Write-Section $t
    $ok = $false
    try {
        if ($WingetIds.ContainsKey($t)) { $ok = [bool](Invoke-Winget $WingetIds[$t]) }
        else {
            switch ($t) {
                'python' { $ok = [bool](Install-Python) }
                'curl' { $ok = [bool](Install-Curl) }
                'docker' { $ok = [bool](Install-Docker) }
                'psql' { $ok = [bool](Install-Psql) }
                'cf' { $ok = [bool](Install-Cf) }
                'claude' { $ok = [bool](Install-Claude) }
                'codex' { $ok = [bool](Install-Codex) }
                'grok' { $ok = [bool](Install-Grok) }
                'antigravity' { $ok = [bool](Install-Antigravity) }
                'claude-plugins' { $ok = [bool](Install-CcPlugins) }
                'agy-plugins' { $ok = [bool](Install-AgyPlugins) }
            }
        }
    } catch { Write-Warn $_.Exception.Message; $ok = $false }
    if ($ok) {
        $ver = ''
        if (-not $DryRun) {
            switch ($t) {
                'grok' { $s = Get-GrokState (Get-GrokHome); if ($s.Version) { $ver = "$($s.Version) [$($s.Kind)]" } }
                'ripgrep' { $ver = Get-Version 'rg' }
                'cf' { $ver = Get-Version 'cloudflare' }
                'antigravity' { $ver = Get-Version 'agy' }
                'claude-plugins' { }
                'agy-plugins' { }
                'claude-desktop' { }
                'github-desktop' { }
                default { $ver = Get-Version $t }
            }
        }
        if ($DryRun) { Add-Result $t 'planned' '' } else { Write-Host "  OK $ver" -ForegroundColor Green; Add-Result $t 'OK' $ver }
    } else {
        Write-Host "  FAILED: $t (carrying on with the rest)" -ForegroundColor Red
        Add-Result $t 'FAILED' 'see the messages above'
        $script:Failed++
    }
}

Write-Section 'Summary'
foreach ($r in $script:Results) {
    $color = 'Yellow'
    if ($r.Status -in @('OK', 'planned')) { $color = 'Green' } elseif ($r.Status -eq 'FAILED') { $color = 'Red' }
    Write-Host ('  {0,-15} {1,-8} {2}' -f $r.Name, $r.Status, $r.Detail) -ForegroundColor $color
}
Write-Host ''
if ($script:Failed -gt 0) { Write-Warn "$($script:Failed) item(s) failed. Fix what the messages above say, then run this again; it only redoes what's needed." }
elseif ($DryRun) { Write-Host 'Dry run finished; nothing was changed.' -ForegroundColor Green }
else { Write-Host 'All done.' -ForegroundColor Green }
Write-Note 'Close this window and open a NEW one so it finds all the new commands.'
Write-Note 'This script never signs in. If an AI CLI is signed out, sign in yourself (claude, codex login, grok login, agy).'
if ($transcribing) {
    Write-Host ''
    Write-Note "A copy of everything above is saved in: $logFile"
    try { Stop-Transcript | Out-Null } catch { }
}
if ($script:Failed -gt 0) { exit 1 }
exit 0
