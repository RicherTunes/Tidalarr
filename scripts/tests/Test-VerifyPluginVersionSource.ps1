param()

$ErrorActionPreference = 'Stop'
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$verifyPluginPath = Join-Path $repoRoot 'scripts\verify-plugin.ps1'

try {
    & $verifyPluginPath
}
catch {
    Write-Host "FAIL: Plugin manifest verification did not resolve the pinned Common version: $_"
    exit 1
}

Write-Host 'PASS: Plugin manifest verification resolved the pinned Common version.'
