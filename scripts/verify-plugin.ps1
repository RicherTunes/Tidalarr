param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Resolve-Path "$PSScriptRoot/.."
$manifestPath = Join-Path $repoRoot 'plugin.json'
$modulePath = Join-Path $repoRoot 'src/Tidalarr/Integration/TidalModule.cs'
$commonCsproj = Join-Path $repoRoot 'ext/Lidarr.Plugin.Common/src/Lidarr.Plugin.Common.csproj'

if (-not (Test-Path $manifestPath)) {
    throw "plugin.json not found at $manifestPath"
}
if (-not (Test-Path $modulePath)) {
    throw "TidalModule.cs not found at $modulePath"
}
if (-not (Test-Path $commonCsproj)) {
    throw "Lidarr.Plugin.Common.csproj not found at $commonCsproj"
}

$manifest = Get-Content -Path $manifestPath -Raw | ConvertFrom-Json

$commonVersionMatch = Select-String -Path $commonCsproj -Pattern '<Version>(?<ver>[^<]+)</Version>' | Select-Object -First 1
if (-not $commonVersionMatch) {
    $commonRoot = Split-Path -Path (Split-Path -Path $commonCsproj -Parent) -Parent
    $commonVersionProps = Join-Path $commonRoot 'Directory.Build.props'
    if (Test-Path $commonVersionProps) {
        $commonVersionMatch = Select-String -Path $commonVersionProps -Pattern '<Version>(?<ver>[^<]+)</Version>' | Select-Object -First 1
    }
}
if (-not $commonVersionMatch) {
    throw "Unable to locate <Version> in Lidarr.Plugin.Common.csproj or its Directory.Build.props"
}
$commonVersion = $commonVersionMatch.Matches[0].Groups['ver'].Value.Trim()

# TidalModule.Version is derived from the assembly version at runtime (no hardcoded
# const — see TidalModule.cs, which deliberately removed the literal to stop version
# drift). The canonical declared version is the top-level VERSION file that flows
# VERSION -> Directory.Build.props -> assembly -> plugin.json.
$versionFile = Join-Path $repoRoot 'VERSION'
if (-not (Test-Path $versionFile)) {
    throw "VERSION file not found at $versionFile"
}
$moduleVersion = (Get-Content -Path $versionFile -Raw).Trim()
if (-not $moduleVersion) {
    throw "VERSION file is empty"
}

$hostVersionTarget = '3.1.2.4913'
$apiMajorPattern = '^1\.x$'

$errors = @()
if (-not $manifest.version) {
    $errors += 'plugin.json missing version field.'
}
elseif ($manifest.version -ne $moduleVersion) {
    $errors += "plugin.json version '$($manifest.version)' does not match VERSION file '$moduleVersion'."
}

if (-not $manifest.commonVersion) {
    $errors += 'plugin.json missing commonVersion field.'
}
elseif ($manifest.commonVersion -ne $commonVersion) {
    $errors += "plugin.json commonVersion '$($manifest.commonVersion)' does not match Lidarr.Plugin.Common.csproj version '$commonVersion'."
}

if (-not $manifest.apiVersion) {
    $errors += 'plugin.json missing apiVersion field.'
}
elseif ($manifest.apiVersion -notmatch $apiMajorPattern) {
    $errors += "plugin.json apiVersion '$($manifest.apiVersion)' does not satisfy pattern $apiMajorPattern."
}

$minHost = $manifest.minHostVersion
if (-not $minHost) {
    $errors += 'plugin.json missing minHostVersion field.'
}
elseif ($minHost -ne $hostVersionTarget) {
    $errors += "plugin.json minHostVersion '$minHost' expected '$hostVersionTarget'."
}

# `minimumVersion` is deprecated since 2026-03-01 in favor of `minHostVersion`
# (Common's packaging-gates MAN004 lint hard-bans it). Reject it here too so the
# script and the gate agree.
$legacyMin = $manifest.PSObject.Properties['minimumVersion']
if ($null -ne $legacyMin) {
    $errors += "plugin.json contains deprecated key 'minimumVersion'; use 'minHostVersion' instead (MAN004)."
}

if ($errors.Count -gt 0) {
    Write-Error ("Plugin manifest verification failed:`n - " + ($errors -join "`n - "))
    exit 1
}

Write-Host "Manifest validation succeeded: version $($manifest.version), common $($manifest.commonVersion), host $hostVersionTarget" -ForegroundColor Green

