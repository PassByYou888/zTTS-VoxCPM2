<#
.SYNOPSIS
  Start the zTTS-VoxCPM2 LingoFuse service in the background (App "TTS", endpoint ipc:tts).
.DESCRIPTION
  Launches tts_lf_service.py with the given Python (default: $env:TTS_LF_PYTHON or the python on PATH),
  redirects stdout/stderr to logs\service_stdout.log / service_stderr.log and returns immediately.
  The service self-registers on LingoFuse; Pascal clients (TTTSServiceManager.EnsureService) can also
  start it on demand.
#>
param(
    [string]$Python = '',
    [string]$Endpoint = 'ipc:tts',
    [switch]$Foreground
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$script = Join-Path $root 'tts_lf_service.py'
$logs = Join-Path $root 'logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
if (-not $Python) { $Python = if ($env:TTS_LF_PYTHON) { $env:TTS_LF_PYTHON } else { 'python' } }
$pyCmd = Get-Command $Python -ErrorAction SilentlyContinue
if (-not $pyCmd) { throw "Python not found: $Python (set TTS_LF_PYTHON or pass -Python)" }
$PythonExe = $pyCmd.Source
if (-not (Test-Path -LiteralPath $script)) { throw "Service script not found: $script" }
$out = Join-Path $logs 'service_stdout.log'
$err = Join-Path $logs 'service_stderr.log'
if ($Foreground) {
    & $PythonExe -X utf8 $script --endpoint $Endpoint
    exit $LASTEXITCODE
}
$p = Start-Process -FilePath $PythonExe -ArgumentList '-X', 'utf8', $script, '--endpoint', $Endpoint `
    -WorkingDirectory $root -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput $out -RedirectStandardError $err
Write-Host ("zTTS-VoxCPM2 service started: pid={0} endpoint={1}" -f $p.Id, $Endpoint)
Write-Host ("  stdout -> {0}" -f $out)
Write-Host ("  stderr -> {0}" -f $err)
Write-Host ("  self-test: & '{0}' '{1}' --info" -f $Python, $script)