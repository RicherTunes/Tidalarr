#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Update or verify packaging/expected-contents.txt from the latest Tidalarr package.
#>
param(
    [switch]$Update,
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$commonRoot = Join-Path $repoRoot 'ext/Lidarr.Plugin.Common'
$pluginPack = Join-Path $commonRoot 'tools/PluginPack.psm1'
$generator = Join-Path $commonRoot 'scripts/generate-expected-contents.ps1'

Import-Module $pluginPack -Force
$zipPath = New-PluginPackage `
    -Csproj (Join-Path $repoRoot 'src/Tidalarr/Tidalarr.csproj') `
    -Manifest (Join-Path $repoRoot 'plugin.json') `
    -Framework 'net8.0' `
    -Configuration 'Release' `
    -RequireCanonicalAbstractions `
    -AdditionalKeepAssemblies @('System.Security.Cryptography.ProtectedData.dll')

$generatorArgs = @{
    ZipPath = $zipPath
    ManifestPath = (Join-Path $repoRoot 'packaging/expected-contents.txt')
    PluginName = 'Tidalarr'
}
if ($Update) { $generatorArgs['Update'] = $true }
if ($Check) { $generatorArgs['Check'] = $true }

& $generator @generatorArgs

$lastExitCodeVariable = Get-Variable -Name LASTEXITCODE -Scope Global -ErrorAction SilentlyContinue
if ($lastExitCodeVariable -and $null -ne $lastExitCodeVariable.Value -and $lastExitCodeVariable.Value -ne 0) {
    exit $lastExitCodeVariable.Value
}
