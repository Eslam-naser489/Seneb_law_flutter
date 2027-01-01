# Dot-source only the probe library. No task, local state, or desktop notifications.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/health.ps1" -Attempts 3 -TimeoutSeconds 8
$source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '../../lib/features/subscription/subscription_service.dart'))
if (!$source.Contains('fwdoirnmyazhfkxdafim.supabase.co')) { throw 'Unexpected project configuration' }
$key = [regex]::Match($source,'\bsb_publishable_[A-Za-z0-9_-]{12,200}').Value
if (!$key) { throw 'Missing publishable key' }
$report = Read-SenebHealth $key
$report | ConvertTo-Json -Depth 8 -Compress
# A blocked external connectivity probe alone is not a Seneb failure.
if ($report.state -eq 'InternetProbeFailed') {
 Write-Output 'Independent probe unavailable. Project checks passed.'
}
if ($env:GITHUB_OUTPUT) {
 "state=$($report.state)" | Add-Content -LiteralPath $env:GITHUB_OUTPUT -Encoding utf8
}
