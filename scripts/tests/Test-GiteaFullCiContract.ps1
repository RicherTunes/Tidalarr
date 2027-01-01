param()

$ErrorActionPreference = 'Stop'

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$workflowPath = Join-Path $repoRoot '.gitea\workflows\ci.yml'
$verifyLocalPath = Join-Path $repoRoot 'scripts\verify-local.ps1'
$exportHostPath = Join-Path $repoRoot 'scripts\ci\export-lidarr-host.sh'
$hostAssemblyManifestPath = Join-Path $repoRoot 'scripts\ci\lidarr-host-sha256.txt'
$failures = New-Object System.Collections.Generic.List[string]
$runnerOwnedScriptPattern = '(ecosystem-parity-lint|lint-date-parsing|lint-sync-over-async|lint-test-traits|lint-doc-script-refs|lint-gitea-secret-scan)\.ps1'
$runnerSkipSwitchPattern = '-(SkipDateParsing|SkipSyncOverAsync|SkipTestTraits|SkipEcosystemParity|SkipVersionContract|SkipPluginContractTests|SkipDocRefs|SkipGiteaSecretScan)\b'

function Assert-Condition {
    param(
        [bool]$Condition,
        [string]$Message
    )

    if (-not $Condition) {
        $script:failures.Add($Message)
    }
}

Assert-Condition (Test-Path -LiteralPath $workflowPath) "Missing Gitea CI workflow: $workflowPath"
Assert-Condition (Test-Path -LiteralPath $verifyLocalPath) "Missing verify-local wrapper: $verifyLocalPath"

if ($failures.Count -eq 0) {
    $rawContent = Get-Content -LiteralPath $workflowPath -Raw
    $content = ((Get-Content -LiteralPath $workflowPath | Where-Object {
        -not $_.TrimStart().StartsWith('#')
    }) -join "`n")
    $verifyLocal = Get-Content -LiteralPath $verifyLocalPath -Raw
    $exportHost = if (Test-Path -LiteralPath $exportHostPath) { Get-Content -LiteralPath $exportHostPath -Raw } else { '' }

    Assert-Condition ($content -match '(?m)^\s*verify:\s*$') `
        'Gitea CI must include a verify job, not only lint.'
    Assert-Condition ($content -match 'scripts/verify-local\.ps1') `
        'Gitea verify job must run the shared Common local-ci pipeline through scripts/verify-local.ps1.'
    Assert-Condition ($content -match '8\.0\.x') `
        'Gitea verify job must install/use the .NET 8 SDK.'
    Assert-Condition ($content -match 'pwsh .*scripts/verify-local\.ps1|pwsh\s+\.\/scripts\/verify-local\.ps1') `
        'Gitea verify job must invoke verify-local.ps1 with PowerShell.'
    Assert-Condition ($content -match 'run-plugin-lint-gates\.ps1') `
        'Gitea lint job must invoke Common run-plugin-lint-gates.ps1.'
    Assert-Condition ($content -notmatch $runnerOwnedScriptPattern) `
        'Gitea lint job must not call direct Common lint scripts; direct fallback subsets can silently bypass new Common gates.'
    Assert-Condition ($content -notmatch $runnerSkipSwitchPattern) `
        'Gitea lint job must not pass skip switches to the shared Common lint runner.'
    Assert-Condition ($content -notmatch '-SkipTests') `
        'Gitea verify job must not skip tests.'
    Assert-Condition (Test-Path -LiteralPath $exportHostPath) `
        'Gitea verify job must have the pinned socketless host-assembly exporter.'
    Assert-Condition (Test-Path -LiteralPath $hostAssemblyManifestPath) `
        'Gitea verify job must have the expected host-assembly SHA-256 manifest.'
    Assert-Condition ($exportHost -match 'ghcr\.io/hotio/lidarr@sha256:[0-9a-f]{64}') `
        'Host-assembly export must use a digest-pinned Lidarr image.'
    Assert-Condition ($exportHost -match 'sha256sum\s+-c' -and $exportHost -match 'crane_sha') `
        'Host-assembly export must verify the pinned crane download and assembly hashes.'
    Assert-Condition ($exportHost -match 'test\s+-s\s+.*Lidarr\.Core\.dll') `
        'Host-assembly export must fail if the required host assembly is missing.'

    $exportStepName = '- name: Export and verify pinned Lidarr host assemblies'
    $verifyStepName = '- name: Full local-ci verification'
    $exportStepIndex = $content.IndexOf($exportStepName, [StringComparison]::Ordinal)
    $verifyStepIndex = $content.IndexOf($verifyStepName, [StringComparison]::Ordinal)
    $exportStepBeforeVerify = $false
    if ($exportStepIndex -ge 0 -and $verifyStepIndex -gt $exportStepIndex) {
        $exportStepContent = $content.Substring($exportStepIndex, $verifyStepIndex - $exportStepIndex)
        $exportStepBeforeVerify = $exportStepContent -match 'bash\s+scripts/ci/export-lidarr-host\.sh'
    }
    Assert-Condition $exportStepBeforeVerify `
        'Pinned host-assembly export and validation must run before verify-local.ps1.'

    $verifyInvocationPattern = '(?m)^\s*run:\s*pwsh\s+\./scripts/verify-local\.ps1(?<arguments>[^\r\n]*)$'
    $verifyInvocations = [regex]::Matches($content, $verifyInvocationPattern)
    $skipExtractCount = [regex]::Matches($content, '-SkipExtract\b').Count
    $otherSkipSwitch = $content -match '-Skip(?!Extract\b)[A-Za-z]*\b|-NoRestore\b'
    $exactVerifiedSkipExtract = $false
    if ($verifyInvocations.Count -eq 1 -and $skipExtractCount -eq 1 -and -not $otherSkipSwitch) {
        $exactVerifiedSkipExtract = $verifyInvocations[0].Groups['arguments'].Value.Trim() -ceq '-SkipExtract' -and $exportStepBeforeVerify
    }
    Assert-Condition $exactVerifiedSkipExtract `
        'Only the direct verify-local.ps1 -SkipExtract call is allowed, after pinned export validation; extra or misplaced skip switches are forbidden.'
    Assert-Condition ($content -notmatch '(?m)^\s*continue-on-error\s*:\s*true\s*$') `
        'Gitea verify job must not be allowed to continue on failure.'
    Assert-Condition ($content -notmatch '(?m)^\s*if\s*:\s*(false|\$\{\{\s*false\s*\}\})\s*$') `
        'Gitea verify job must not be disabled with if: false.'
    Assert-Condition ($content -notmatch '\|\|\s*true') `
        'Gitea verify job must not swallow failures with || true.'
    Assert-Condition ($content -notmatch '(?m)^\s*exit\s+0\s*$') `
        'Gitea verify job must not force a successful exit.'
    Assert-Condition ($rawContent -notmatch 'LINT-ONLY|LOCAL-VALIDATION-ONLY|build \+ tests remain LOCAL') `
        'Gitea CI comments must not describe build/test as local-only after enabling verify.'
    Assert-Condition ($verifyLocal -match 'RequireHermeticTests\s*=\s*\$true') `
        'verify-local.ps1 must fail if the Gitea hermetic test filter matches zero tests.'
}

if ($failures.Count -gt 0) {
    Write-Host 'FAIL: Gitea full CI contract'
    foreach ($failure in $failures) {
        Write-Host " - $failure"
    }
    exit 1
}

Write-Host 'PASS: Gitea full CI contract'
