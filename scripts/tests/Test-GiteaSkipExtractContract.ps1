$ErrorActionPreference = 'Stop'
$contractSource = Join-Path $PSScriptRoot 'Test-GiteaFullCiContract.ps1'
$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('tidalarr-skip-extract-contract-' + [guid]::NewGuid().ToString('N'))

function Invoke-ContractFixture {
    param([string]$Workflow)
    $repo = Join-Path $tempRoot ([guid]::NewGuid().ToString('N'))
    $tests = Join-Path $repo 'scripts\tests'
    $workflowDir = Join-Path $repo '.gitea\workflows'
    $ciDir = Join-Path $repo 'scripts\ci'
    New-Item -ItemType Directory -Path $tests,$workflowDir,$ciDir -Force | Out-Null
    Copy-Item -LiteralPath $contractSource -Destination (Join-Path $tests 'Test-GiteaFullCiContract.ps1')
    Set-Content -LiteralPath (Join-Path $workflowDir 'ci.yml') -Value $Workflow -Encoding utf8
    Set-Content -LiteralPath (Join-Path $repo 'scripts\verify-local.ps1') -Value '$RequireHermeticTests = $true' -Encoding utf8
    Set-Content -LiteralPath (Join-Path $ciDir 'export-lidarr-host.sh') -Value 'image="ghcr.io/hotio/lidarr@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"; crane_sha=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; sha256sum -c; test -s host/Lidarr.Core.dll' -Encoding utf8
    Set-Content -LiteralPath (Join-Path $ciDir 'lidarr-host-sha256.txt') -Value 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  Lidarr.Core.dll' -Encoding utf8
    $result = & pwsh -NoProfile -File (Join-Path $tests 'Test-GiteaFullCiContract.ps1') 2>&1
    return [pscustomobject]@{ ExitCode=$LASTEXITCODE; Output=($result -join "`n") }
}
function Assert-Result { param([bool]$Condition,[string]$Message); if(-not $Condition){ throw $Message } }

$valid = @('name: CI','on:','  workflow_dispatch:','  push:','    branches: ["**"]','env:','  DOTNET_VERSION: 8.0.x','jobs:','  lint:','    steps:','      - run: ./ext/Lidarr.Plugin.Common/scripts/ci/run-plugin-lint-gates.ps1','  verify:','    steps:','      - name: Export and verify pinned Lidarr host assemblies','        run: bash scripts/ci/export-lidarr-host.sh','      - name: Full local-ci verification','        run: pwsh ./scripts/verify-local.ps1 -SkipExtract') -join "`n"
$misordered = @('name: CI','on:','  workflow_dispatch:','  push:','    branches: ["**"]','env:','  DOTNET_VERSION: 8.0.x','jobs:','  lint:','    steps:','      - run: ./ext/Lidarr.Plugin.Common/scripts/ci/run-plugin-lint-gates.ps1','  verify:','    steps:','      - name: Full local-ci verification','        run: pwsh ./scripts/verify-local.ps1 -SkipExtract','      - name: Export and verify pinned Lidarr host assemblies','        run: bash scripts/ci/export-lidarr-host.sh') -join "`n"
$unsafe = $valid.Replace('verify-local.ps1 -SkipExtract','verify-local.ps1 -SkipExtract -SkipTests')
$misplaced = $valid.Replace('run: pwsh ./scripts/verify-local.ps1 -SkipExtract','run: bash pwsh ./scripts/verify-local.ps1 -SkipExtract')

try {
    New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
    $good = Invoke-ContractFixture $valid
    if ($good.ExitCode -ne 0) { Write-Host $good.Output }
    Assert-Result ($good.ExitCode -eq 0) 'Verified export then exact -SkipExtract should pass.'
    $badOrder = Invoke-ContractFixture $misordered
    Assert-Result ($badOrder.ExitCode -ne 0) 'SkipExtract before export validation must fail.'
    $badSwitch = Invoke-ContractFixture $unsafe
    Assert-Result ($badSwitch.ExitCode -ne 0) 'Additional skip switches must fail.'
    $badPlacement = Invoke-ContractFixture $misplaced
    Assert-Result ($badPlacement.ExitCode -ne 0) 'Misplaced SkipExtract must fail.'
    Write-Host 'PASS: verified SkipExtract allowed; unsafe and misplaced invocations rejected.'
} finally {
    if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
}

