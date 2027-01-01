param(
    [ValidateSet("Debug", "Release")]
    [string]$Configuration = "Debug",

    [switch]$Deploy,
    [string]$DeployPath = "",

    [switch]$Clean,
    [switch]$Restore,
    [switch]$NoBuild,
    [switch]$Package,
    [switch]$VerboseOutput,
    [switch]$UsePrebuiltAssemblies,
    [string]$LidarrVersion = "3.1.2.4913",
    [switch]$SkipHostBridge,
    [switch]$Help
)

$ErrorActionPreference = "Stop"
$scriptRoot = Split-Path -Parent $PSCommandPath
Push-Location $scriptRoot

function Show-Help {
    Write-Host "🔨 Tidalarr Build Script" -ForegroundColor Green
    Write-Host ""
    Write-Host "USAGE:" -ForegroundColor Cyan
    Write-Host "  .\build.ps1 [options]" -ForegroundColor White
    Write-Host ""
    Write-Host "CONFIGURATIONS:" -ForegroundColor Cyan
    Write-Host "  Debug                 Debug build with symbols (default)" -ForegroundColor White
    Write-Host "  Release               Optimized release build" -ForegroundColor White
    Write-Host ""
    Write-Host "OPTIONS:" -ForegroundColor Cyan
    Write-Host "  -Deploy               Auto-deploy to test Lidarr instance" -ForegroundColor White
    Write-Host "  -DeployPath <path>    Custom deployment path" -ForegroundColor White
    Write-Host "  -Clean                Clean before building" -ForegroundColor White
    Write-Host "  -Restore              Force restore packages" -ForegroundColor White
    Write-Host "  -NoBuild              Skip build (use with -Clean/-Restore)" -ForegroundColor White
    Write-Host "  -VerboseOutput        Show detailed build output" -ForegroundColor White
    Write-Host "  -Package             Create a distributable zip using shared tooling" -ForegroundColor White
    Write-Host "  -UsePrebuiltAssemblies Build against pre-built Lidarr binaries" -ForegroundColor White
    Write-Host "  -LidarrVersion        Target Lidarr version when overriding assemblies" -ForegroundColor White
    Write-Host "  -Help                 Show this help" -ForegroundColor White
    Write-Host ""
    Write-Host "EXAMPLES:" -ForegroundColor Cyan
    Write-Host "  .\build.ps1                          # Debug build" -ForegroundColor Gray
    Write-Host "  .\build.ps1 Release                  # Release build" -ForegroundColor Gray
    Write-Host "  .\build.ps1 -Deploy                  # Debug build + auto-deploy" -ForegroundColor Gray
    Write-Host "  .\build.ps1 Release -Deploy          # Release build + deploy" -ForegroundColor Gray
    Write-Host "  .\build.ps1 -Clean -Restore          # Clean, restore, and build" -ForegroundColor Gray
    Write-Host "  .\build.ps1 -DeployPath C:\Test      # Deploy to custom location" -ForegroundColor Gray
    Write-Host "  .\build.ps1 -UsePrebuiltAssemblies   # Use CI approach" -ForegroundColor Gray
    Write-Host ""
    Write-Host "DEFAULT DEPLOY PATH:" -ForegroundColor Cyan
    Write-Host "  X:\lidarr-hotio-test2\plugins\RicherTunes\Tidalarr" -ForegroundColor Gray
    Write-Host ""
}

if ($Help) {
    Show-Help
    Pop-Location
    exit 0
}

if (-not (Test-Path "Tidalarr.sln")) {
    Write-Host "❌ Error: Please run this script from the Tidalarr repository root" -ForegroundColor Red
    Write-Host "   Current directory: $(Get-Location)" -ForegroundColor Yellow
    Pop-Location
    exit 1
}

$pluginProject = "src/Tidalarr/Tidalarr.csproj"
$defaultDeployPath = "X:/lidarr-hotio-test2/plugins/RicherTunes/Tidalarr"

Write-Host "🔨 Building Tidalarr Plugin" -ForegroundColor Green
Write-Host "Configuration: $Configuration" -ForegroundColor Cyan

if ($Clean) {
    Write-Host ""
    Write-Host "🧹 Cleaning solution..." -ForegroundColor Blue
    try {
        dotnet clean src/Tidalarr/Tidalarr.csproj --configuration  $Configuration --verbosity minimal 
        Write-Host "✅ Clean complete" -ForegroundColor Green
    }
    catch {
        Write-Host "⚠️ Clean failed: $_" -ForegroundColor Yellow
    }
}

if ($Restore -or $SkipHostBridge -or -not (Test-Path "packages.lock.json")) {
    Write-Host ""
    Write-Host "📦 Restoring packages..." -ForegroundColor Blue
    try {
        $restoreParams = @("Tidalarr.sln", "--verbosity", "minimal")
        if ($SkipHostBridge) {
            $restoreParams += "-p:SkipHostBridge=true"
        }

        dotnet restore @restoreParams
        if ($LASTEXITCODE -ne 0) {
            throw "dotnet restore failed with exit code $LASTEXITCODE"
        }
        Write-Host "✅ Restore complete" -ForegroundColor Green
    }
    catch {
        Write-Host "❌ Restore failed: $_" -ForegroundColor Red
        Pop-Location
        exit 1
    }
}

if (-not $NoBuild) {
    Write-Host ""
    Write-Host "🔧 Preparing build" -ForegroundColor Blue

    if (-not $UsePrebuiltAssemblies -and (Test-Path "ext/Lidarr-source/src/Directory.Build.props")) {
        Write-Host "🔧 Lidarr sources detected. Target assembly version: $LidarrVersion" -ForegroundColor Blue
    }
    elseif ($UsePrebuiltAssemblies) {
        Write-Host "📦 Using pre-built Lidarr assemblies" -ForegroundColor Blue
    }

    $buildParams = @(
        $pluginProject,
        "--configuration", $Configuration,
        "--no-restore",
        "-p:RunAnalyzersDuringBuild=false",
        "-p:EnableNETAnalyzers=false",
        "-p:TreatWarningsAsErrors=false"
    )

    if ($SkipHostBridge) {
        $buildParams += "-p:SkipHostBridge=true"
        Write-Host "⚠️ SkipHostBridge enabled - LidarrNative integration layer excluded" -ForegroundColor Yellow
    }

    if (-not $UsePrebuiltAssemblies -and (Test-Path "ext/Lidarr-source/src/Directory.Build.props")) {
        $buildParams += "-p:LidarrAssemblyVersion=$LidarrVersion"
    }

    if ($Deploy) {
        $deployTarget = if ([string]::IsNullOrWhiteSpace($DeployPath)) { $defaultDeployPath } else { $DeployPath }
        $buildParams += "-p:EnablePluginDeployment=true"
        $buildParams += "-p:LidarrPluginDeployPath=$deployTarget"
        Write-Host "🚀 Plugin deployment enabled" -ForegroundColor Cyan
        Write-Host "📁 Deploy path: $deployTarget" -ForegroundColor Cyan
    }

    if ($VerboseOutput) {
        $buildParams += "--verbosity", "normal"
    }
    else {
        $buildParams += "--verbosity", "minimal"
    }

    Write-Host ""
    Write-Host "🔨 Building..." -ForegroundColor Blue
    try {
        & dotnet build @buildParams
        if ($LASTEXITCODE -ne 0) {
            Write-Host "❌ Build failed" -ForegroundColor Red
            Write-Host "💡 Try running with -VerboseOutput for more details" -ForegroundColor Yellow
            Pop-Location
            exit 1
        }
    }
    catch {
        Write-Host "❌ Build failed: $_" -ForegroundColor Red
        Pop-Location
        exit 1
    }

    Write-Host ""
    Write-Host "✅ Build successful" -ForegroundColor Green
    Write-Host "📍 Output: src\Tidalarr\bin\$Configuration" -ForegroundColor Gray
    
    if ($Package) {
        Write-Host "📦 Packaging plugin..." -ForegroundColor Blue
        $modulePath = Join-Path $scriptRoot 'ext/Lidarr.Plugin.Common/tools/PluginPack.psm1'
        Import-Module $modulePath -Force
        $manifestPath = Join-Path $scriptRoot 'plugin.json'

        # Merged/internalized Common + Abstractions policy with entrypoint validation
        $packagePath = New-PluginPackage `
            -Csproj $pluginProject `
            -Manifest $manifestPath `
            -Framework 'net8.0' `
            -Configuration $Configuration `
            -AdditionalKeepAssemblies @('System.Security.Cryptography.ProtectedData.dll') `
            -ResolveEntryPoints
        Write-Host "✅ Package created: $packagePath" -ForegroundColor Green

        try {
            $hashPath = "$packagePath.sha256"
            $metadataPath = "$packagePath.metadata.json"

            # Compute SHA256 hash
            $hash = (Get-FileHash -Path $packagePath -Algorithm SHA256).Hash.ToLowerInvariant()
            Set-Content -Path $hashPath -Value $hash -Encoding UTF8

            # Extract assembly list from package
            $zip = [System.IO.Compression.ZipFile]::OpenRead($packagePath)
            $dlls = $zip.Entries | Where-Object { $_.Name -like '*.dll' } | ForEach-Object { $_.Name }
            $zip.Dispose()

            # Create metadata JSON
            $metadata = @{
                packageName = [System.IO.Path]::GetFileName($packagePath)
                sha256 = $hash
                assemblies = $dlls
                createdAt = (Get-Date -Format 'o')
            } | ConvertTo-Json -Depth 3
            Set-Content -Path $metadataPath -Value $metadata -Encoding UTF8

            Write-Host "📝 Hash written to: $hashPath" -ForegroundColor Gray
            Write-Host "📝 Metadata written to: $metadataPath" -ForegroundColor Gray
        }
        catch {
            Write-Host "Failed to write packaging metadata: $_" -ForegroundColor Yellow
        }

    }

    if ($Deploy) {
        Write-Host "🚀 Plugin deployed; restart Lidarr to load the update" -ForegroundColor Green
    }
}
else {
    Write-Host "⚙️ Build skipped (-NoBuild)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "🎉 Build script completed" -ForegroundColor Green

if (-not $Deploy -and -not $NoBuild) {
    Write-Host ""
    Write-Host "💡 Next steps:" -ForegroundColor Cyan
    Write-Host "  To deploy automatically: .\build.ps1 $Configuration -Deploy" -ForegroundColor White
    Write-Host "  Plugin binaries: src\Tidalarr\bin\$Configuration" -ForegroundColor White
    Write-Host "  Manual deploy: copy the build output to your Lidarr plugins folder" -ForegroundColor White
}

Pop-Location





