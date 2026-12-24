<#
.SYNOPSIS
  Copy the LingoFuse native runtime DLLs into .\deploy (not tracked by Git).
.DESCRIPTION
  zTTS-VoxCPM2 talks to the Python service through LingoFuse. The four native DLLs
  (LingoFuse64.dll, z_ipc_64.dll, mimalloc64.dll, mimalloc-redirect.dll) are
  binary artifacts and are therefore ignored by Git; obtain them from a
  LingoFuse release package or a local LingoFuse build and run this script.

  Source resolution order:
    1. -Source <directory containing the 4 DLLs>
    2. $env:LF_RUNTIME_DIR
    3. .\deploy already complete -> nothing to do
    4. <repo>\..\LingoFuse\Binary, <repo>\..\LingoFuse\bin
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\fetch_runtime.ps1 -Source <LingoFuse-Binary-dir>
#>
param(
    [string]$Source = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$deploy = Join-Path $root 'deploy'
$names = @('LingoFuse64.dll', 'z_ipc_64.dll', 'mimalloc64.dll', 'mimalloc-redirect.dll')

function Test-Complete([string]$dir) {
    foreach ($n in $names) {
        if (-not (Test-Path -LiteralPath (Join-Path $dir $n))) { return $false }
    }
    return $true
}

if (Test-Complete $deploy) {
    Write-Host "deploy directory is complete: $deploy"
    exit 0
}

$candidates = @()
if ($Source) { $candidates += $Source }
if ($env:LF_RUNTIME_DIR) { $candidates += $env:LF_RUNTIME_DIR }
$candidates += @(
    (Join-Path (Split-Path -Parent $root) 'LingoFuse\Binary'),
    (Join-Path (Split-Path -Parent $root) 'LingoFuse\bin')
)
$found = $null
foreach ($c in $candidates) {
    if ($c -and (Test-Path -LiteralPath $c) -and (Test-Complete $c)) { $found = $c; break }
}
if (-not $found) {
    Write-Host "No complete LingoFuse runtime directory was found. Download or build LingoFuse, then run:" -ForegroundColor Yellow
    Write-Host "  powershell -File scripts\fetch_runtime.ps1 -Source <directory-containing-the-4-DLLs>"
    Write-Host "Required files: $($names -join ', ')"
    exit 1
}
New-Item -ItemType Directory -Force -Path $deploy | Out-Null
foreach ($n in $names) {
    Copy-Item -LiteralPath (Join-Path $found $n) -Destination (Join-Path $deploy $n) -Force
    Write-Host ("copied {0}  <- {1}" -f $n, $found)
}
Write-Host "LingoFuse runtime copied to $deploy"