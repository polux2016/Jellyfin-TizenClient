<#
.SYNOPSIS
    Builds Jellyfin-TizenClient into a signed .wgt package, optionally installs it on a TV.

.EXAMPLE
    ./scripts/build.ps1                                  # build web + package with the active certificate profile
    ./scripts/build.ps1 -Profile MyTvCert                # sign with a specific security profile
    ./scripts/build.ps1 -SkipWeb                         # reuse the existing jellyfin-web build
    ./scripts/build.ps1 -Install -TvIp 192.168.1.50      # build, connect to the TV and install
#>
[CmdletBinding()]
param(
    # jellyfin-web branch or tag. Should match your Jellyfin server version.
    [string]$WebRef = 'release-10.11.z',
    # Tizen security profile used for signing (see `tizen security-profiles list`). Empty = active profile.
    [string]$Profile = '',
    # Skip cloning/building jellyfin-web and reuse .build/jellyfin-web/dist.
    [switch]$SkipWeb,
    # Build jellyfin-web in development mode (unminified, easier to debug).
    [switch]$DevBuild,
    # Install on a TV after packaging.
    [switch]$Install,
    # TV IP address (needed with -Install unless the TV is already connected via sdb).
    [string]$TvIp = '',
    [string]$TizenStudio = 'C:\tizen-studio'
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$BuildDir = Join-Path $Root '.build'
$WebDir = Join-Path $BuildDir 'jellyfin-web'
$Tizen = Join-Path $TizenStudio 'tools\ide\bin\tizen.bat'
$Sdb = Join-Path $TizenStudio 'tools\sdb.exe'

function Invoke-Step([string]$Name, [scriptblock]$Block) {
    Write-Host "`n=== $Name ===" -ForegroundColor Cyan
    # Native tools (npm, git, tizen) write warnings to stderr; in Windows PowerShell 5.1 that
    # would become a terminating error under 'Stop'. Judge success by exit code instead.
    $global:LASTEXITCODE = 0
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Block } finally { $ErrorActionPreference = $prev }
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw "$Name failed with exit code $LASTEXITCODE" }
}

if (-not (Test-Path $Tizen)) { throw "Tizen CLI not found at $Tizen. Install Tizen Studio CLI or pass -TizenStudio." }

if (-not $SkipWeb) {
    New-Item -ItemType Directory -Force $BuildDir | Out-Null

    Invoke-Step "Fetch jellyfin-web ($WebRef)" {
        if (Test-Path (Join-Path $WebDir '.git')) {
            git -C $WebDir fetch --depth 1 origin $WebRef
            git -C $WebDir checkout --force FETCH_HEAD
        } else {
            git clone --depth 1 --branch $WebRef https://github.com/jellyfin/jellyfin-web.git $WebDir
        }
    }

    Invoke-Step 'Install jellyfin-web dependencies' {
        Push-Location $WebDir
        try { npm ci --no-audit --no-fund } finally { Pop-Location }
    }

    Invoke-Step 'Build jellyfin-web' {
        Push-Location $WebDir
        $env:USE_SYSTEM_FONTS = '1'   # drop bundled fonts -> much smaller package
        try {
            if ($DevBuild) { npm run build:development } else { npm run build:production }
        } finally {
            Remove-Item Env:USE_SYSTEM_FONTS -ErrorAction SilentlyContinue
            Pop-Location
        }
    }
}

if (-not (Test-Path (Join-Path $WebDir 'dist\index.html'))) { throw "jellyfin-web build not found in $WebDir\dist. Run without -SkipWeb." }

Invoke-Step 'Prepare Tizen app (www/)' {
    Push-Location $Root
    $env:JELLYFIN_WEB_DIR = Join-Path $WebDir 'dist'
    try { npm ci --no-audit --no-fund } finally {
        Remove-Item Env:JELLYFIN_WEB_DIR -ErrorAction SilentlyContinue
        Pop-Location
    }
}

Invoke-Step 'Tizen build-web' {
    Push-Location $Root
    try {
        Remove-Item (Join-Path $Root '.buildResult') -Recurse -Force -ErrorAction SilentlyContinue
        & $Tizen build-web -e '.*' -e 'gulpfile.babel.js' -e 'README.md' -e 'docs/*' -e 'scripts/*' -e 'node_modules/*' -e 'package*.json' -e 'yarn.lock' -e '*.wgt'
    } finally { Pop-Location }
}

Invoke-Step 'Tizen package (sign)' {
    Push-Location $Root
    try {
        $pkgArgs = @('package', '-t', 'wgt', '-o', (Join-Path $Root 'dist'))
        if ($Profile) { $pkgArgs += @('-s', $Profile) }
        New-Item -ItemType Directory -Force (Join-Path $Root 'dist') | Out-Null
        & $Tizen @pkgArgs -- (Join-Path $Root '.buildResult')
    } finally { Pop-Location }
}

$Wgt = Get-ChildItem (Join-Path $Root 'dist') -Filter *.wgt | Sort-Object LastWriteTime -Descending | Select-Object -First 1
Write-Host "`nPackage: $($Wgt.FullName) ($([math]::Round($Wgt.Length / 1MB, 1)) MB)" -ForegroundColor Green

if ($Install) {
    if ($TvIp) {
        Invoke-Step "Connect to TV $TvIp" { & $Sdb connect $TvIp }
    }
    # `sdb devices` lines look like: "<serial>   device   <name>" (tab-separated, often with trailing spaces)
    $line = & $Sdb devices | Select-Object -Skip 1 | Where-Object { $_ -match '\sdevice\s' } | Select-Object -First 1
    $Target = if ($line) { ($line.Trim() -split '\s+')[-1] } else { $null }
    if (-not $Target) { throw 'No TV connected. Enable Developer Mode on the TV and pass -TvIp.' }
    Invoke-Step "Install on $Target" { & $Tizen install -n $Wgt.Name -t $Target -- $Wgt.DirectoryName }
    Invoke-Step 'Launch app' { & $Tizen run -p 'JFTizenCli.JellyfinTizenClient' -t $Target }
}
