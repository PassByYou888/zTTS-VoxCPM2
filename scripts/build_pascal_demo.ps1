<#
.SYNOPSIS
  Compile the zTTS-VoxCPM2 Pascal CLI demo with FPC 3.2.2 (Windows x64).
.DESCRIPTION
  -Fu includes this repo's clients\pascal, a Z core Pascal units directory, and a LingoFuse Pascal binding directory.
  Output defaults to demos\pascal\Binary\_1520_ZTTS_VoxCPM2_CLI.exe.
  If deploy\ contains the four LingoFuse native DLLs, they are copied next to the exe.
#>
param(
    [string]$Fpc = $(if ($env:FPC) { $env:FPC } else { 'fpc.exe' }),
    [string]$ZCoreDir = $(if ($env:Z_CORE_DIR) { $env:Z_CORE_DIR } else { '' }),
    [string]$LingoFusePascalDir = $(if ($env:LINGOFUSE_PASCAL_DIR) { $env:LINGOFUSE_PASCAL_DIR } else { '' }),
    [string]$Out = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$parent = Split-Path -Parent $root
if (-not $ZCoreDir) {
    foreach ($c in @($parent, (Join-Path $parent 'rootlink'), (Join-Path $root '..\rootlink'))) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'Z.Core.pas'))) { $ZCoreDir = $c; break }
    }
}
if (-not $LingoFusePascalDir) {
    foreach ($c in @((Join-Path $parent 'LingoFuse\pascal'), (Join-Path $parent 'rootlink\LingoFuse\pascal'))) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'lingofuse_import.pas'))) { $LingoFusePascalDir = $c; break }
    }
}
if (-not $ZCoreDir) { throw 'Z core Pascal units not found; pass -ZCoreDir <dir containing Z.Core.pas> or set Z_CORE_DIR' }
if (-not $LingoFusePascalDir) { throw 'LingoFuse Pascal bindings not found; pass -LingoFusePascalDir <dir containing lingofuse_import.pas> or set LINGOFUSE_PASCAL_DIR' }
if (-not (Test-Path -LiteralPath $Fpc)) {
    $cmd = Get-Command $Fpc -ErrorAction SilentlyContinue
    if ($cmd) { $Fpc = $cmd.Source } else { throw "FPC not found: $Fpc" }
}
$outDir = Join-Path $root 'demos\pascal\Binary'
$dcuDir = Join-Path $root 'Temp\dcu'
New-Item -ItemType Directory -Force -Path $outDir, $dcuDir | Out-Null
if (-not $Out) { $Out = Join-Path $outDir '_1520_ZTTS_VoxCPM2_CLI.exe' }
$lpr = Join-Path $root 'demos\pascal\_1520_ZTTS_VoxCPM2_CLI\ztTTS_VoxCPM2_demo_cli.lpr'
Push-Location (Split-Path -Parent $lpr)
try {
    & $Fpc -Mdelphi "-Fu$(Join-Path $root 'clients\pascal')" "-Fu$ZCoreDir" "-Fu$LingoFusePascalDir" "-FU$dcuDir" "-o$Out" $lpr
    if ($LASTEXITCODE -ne 0) { throw "FPC failed with exit code $LASTEXITCODE" }
} finally { Pop-Location }
$deploy = Join-Path $root 'deploy'
$dlls = @('LingoFuse64.dll', 'z_ipc_64.dll', 'mimalloc64.dll', 'mimalloc-redirect.dll')
if (Test-Path -LiteralPath $deploy) {
    foreach ($n in $dlls) {
        $src = Join-Path $deploy $n
        if (Test-Path -LiteralPath $src) { Copy-Item -LiteralPath $src -Destination (Join-Path (Split-Path -Parent $Out) $n) -Force }
    }
}
Write-Host "built: $Out"
