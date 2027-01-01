$ErrorActionPreference = 'Stop'
$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..\..')
$centralPath = Join-Path $repoRoot 'Directory.Packages.props'
$parityPath = Join-Path $repoRoot 'tests\Tidalarr.Parity.Tests\Tidalarr.Parity.Tests.csproj'
$central = Get-Content -LiteralPath $centralPath -Raw
$parity = Get-Content -LiteralPath $parityPath -Raw

if ($central -notmatch '<PackageVersion Include="System\.Security\.Cryptography\.Xml" Version="8\.0\.5"\s*/>') {
    throw 'Central System.Security.Cryptography.Xml floor must be 8.0.5.'
}
if ($parity -notmatch '<PackageReference Include="System\.Security\.Cryptography\.Xml" Version="8\.0\.5"\s*/>') {
    throw 'Parity project must directly pin System.Security.Cryptography.Xml to 8.0.5.'
}
Write-Host 'PASS: central and parity-direct XML security floors are 8.0.5.'
