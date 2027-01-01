using System.IO.Compression;
using System.Reflection.Metadata;
using System.Reflection.PortableExecutable;
using System.Text.Json;
using Tidalarr.Tests.Utils;

namespace Tidalarr.Tests.Unit.Packaging;

public sealed class PluginPackagingPolicyTests
{
    private static PackagingPolicyBaseline Baseline =>
        PackagingPolicyBaseline.LoadOrDefault(PackagingTestPaths.TryFindPackagingPolicyBaselinePath());

    [PackagingFact]
    [Trait("Category", "Packaging")]
    public void Package_Should_Contain_Required_Assemblies()
    {
        string packagePath = PackagingTestPaths.RequirePackagePath();
        using ZipArchive zip = PackagingTestPaths.OpenPackageZip(packagePath);
        HashSet<string> dlls = GetDllNames(zip);

        foreach (string required in Baseline.RequiredAssemblies)
        {
            Assert.Contains(required, dlls);
        }
    }

    [PackagingFact]
    [Trait("Category", "Packaging")]
    public void Package_Should_Not_Contain_Forbidden_Assemblies()
    {
        string packagePath = PackagingTestPaths.RequirePackagePath();
        using ZipArchive zip = PackagingTestPaths.OpenPackageZip(packagePath);
        HashSet<string> dlls = GetDllNames(zip);

        foreach (string forbidden in Baseline.ForbiddenAssemblies)
        {
            Assert.DoesNotContain(forbidden, dlls);
        }

        // General host-leak guard: allow `Lidarr.Plugin.*` but reject other `Lidarr.*` / `NzbDrone.*`.
        string? hostLeak = dlls.FirstOrDefault(n =>
            (n.StartsWith("Lidarr.", StringComparison.OrdinalIgnoreCase)
             && !n.StartsWith("Lidarr.Plugin.", StringComparison.OrdinalIgnoreCase))
            || n.StartsWith("NzbDrone.", StringComparison.OrdinalIgnoreCase));

        Assert.True(hostLeak == null, $"package must not include host assemblies (Lidarr.* / NzbDrone.*): {hostLeak}");
    }

    [PackagingFact]
    [Trait("Category", "Packaging")]
    public void Package_Should_Have_Reasonable_Size()
    {
        string packagePath = PackagingTestPaths.RequirePackagePath();
        long sizeBytes = new FileInfo(packagePath).Length;

        Assert.True(sizeBytes > 100_000, "a plugin package smaller than this likely indicates a packaging failure");
        Assert.True(sizeBytes < 15 * 1024 * 1024, "package bloat usually indicates an accidental dependency leak");
    }

    /// <summary>
    /// Sub-threshold DLL size means ILRepack's RepackPlugin target didn't run —
    /// Common + Abstractions weren't internalized — so the runtime will fail with
    /// "Could not load file or assembly Lidarr.Plugin.Common / Abstractions" because
    /// the forbidden-list correctly omitted the sidecars but the merge produced nothing.
    /// This is the exact failure mode that broke install of brainarr/qobuzarr/tidalarr
    /// in May 2026 — guard against the regression.
    /// </summary>
    [PackagingFact]
    [Trait("Category", "Packaging")]
    public void Plugin_Dll_Should_Be_Merged_Size()
    {
        string packagePath = PackagingTestPaths.RequirePackagePath();
        using ZipArchive zip = PackagingTestPaths.OpenPackageZip(packagePath);

        ZipArchiveEntry? entry = zip.Entries.FirstOrDefault(e =>
            Path.GetFileName(e.FullName).Equals("Lidarr.Plugin.Tidalarr.dll", StringComparison.OrdinalIgnoreCase));

        Assert.True(entry != null, "Lidarr.Plugin.Tidalarr.dll must be in the package");
        Assert.True(entry!.Length >= 2_000_000,
            $"merged DLL is {entry.Length} bytes but should be at least 2MB (includes internalized Common + Abstractions). " +
            $"A smaller DLL means ILRepack didn't run and runtime will fail with " +
            $"'Could not load file or assembly Lidarr.Plugin.Common / Abstractions'");
    }

    [PackagingFact]
    [Trait("Category", "Packaging")]
    public void Package_Metadata_Should_Match_Contents()
    {
        string packagePath = PackagingTestPaths.RequirePackagePath();
        using ZipArchive zip = PackagingTestPaths.OpenPackageZip(packagePath);

        HashSet<string> dlls = GetDllNames(zip);

        // Verify plugin.json exists and references a valid main assembly
        PluginManifest pluginJson = ReadPluginJson(zip);
        Assert.False(string.IsNullOrWhiteSpace(pluginJson.Main), "plugin.json must specify a Main assembly");
        Assert.Contains(pluginJson.Main!, dlls, StringComparer.OrdinalIgnoreCase);

        // Verify the package contains at least one DLL (the main plugin assembly)
        Assert.NotEmpty(dlls);
    }

    [PackagingFact]
    [Trait("Category", "Packaging")]
    public void Packaged_Plugin_Should_Expose_Favorites_And_Not_Require_Host_ProtectedData()
    {
        string packagePath = PackagingTestPaths.RequirePackagePath();
        using ZipArchive zip = PackagingTestPaths.OpenPackageZip(packagePath);
        PluginManifest manifest = ReadPluginJson(zip);
        HashSet<string> packageFiles = zip.Entries
            .Select(entry => Path.GetFileName(entry.FullName))
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
        Assert.Contains("System.Security.Cryptography.ProtectedData.dll", packageFiles);

        ZipArchiveEntry? main = zip.Entries.SingleOrDefault(e =>
            string.Equals(e.FullName, manifest.Main, StringComparison.Ordinal));
        Assert.NotNull(main);

        using Stream stream = main!.Open();
        using MemoryStream assembly = new();
        stream.CopyTo(assembly);
        assembly.Position = 0;
        using PEReader pe = new(assembly);
        MetadataReader metadata = pe.GetMetadataReader();

        string[] typeNames = metadata.TypeDefinitions
            .Select(handle =>
            {
                TypeDefinition type = metadata.GetTypeDefinition(handle);
                return $"{metadata.GetString(type.Namespace)}.{metadata.GetString(type.Name)}";
            })
            .ToArray();
        Assert.Contains("Tidalarr.Integration.LidarrNative.TidalFavoritesImportList", typeNames);

        string[] references = metadata.AssemblyReferences
            .Select(handle => metadata.GetString(metadata.GetAssemblyReference(handle).Name))
            .ToArray();
        Assert.Contains("System.Security.Cryptography.ProtectedData", references);
    }

    [PackagingFact]
    [Trait("Category", "Packaging")]
    public void Package_Host_References_Should_Not_Exceed_Declared_312_Floor()
    {
        Version expectedFloor = new(3, 1, 2, 4913);
        string packagePath = PackagingTestPaths.RequirePackagePath();
        using ZipArchive zip = PackagingTestPaths.OpenPackageZip(packagePath);
        PluginManifest manifest = ReadPluginJson(zip);

        Assert.Equal(expectedFloor.ToString(), manifest.MinHostVersion);

        ZipArchiveEntry? main = zip.Entries.SingleOrDefault(e =>
            string.Equals(e.FullName, manifest.Main, StringComparison.Ordinal));
        Assert.NotNull(main);

        using Stream stream = main!.Open();
        using MemoryStream buffer = new();
        stream.CopyTo(buffer);
        buffer.Position = 0;
        using PEReader pe = new(buffer);
        MetadataReader metadata = pe.GetMetadataReader();

        List<(string Name, Version Version)> hostReferences = new();
        foreach (AssemblyReferenceHandle handle in metadata.AssemblyReferences)
        {
            AssemblyReference reference = metadata.GetAssemblyReference(handle);
            string name = metadata.GetString(reference.Name);
            if ((name.Equals("Lidarr", StringComparison.Ordinal)
                 || name.StartsWith("Lidarr.", StringComparison.Ordinal))
                && !name.StartsWith("Lidarr.Plugin.", StringComparison.Ordinal))
            {
                hostReferences.Add((name, reference.Version));
            }
        }

        Assert.NotEmpty(hostReferences);
        Assert.All(hostReferences, reference => Assert.True(
            reference.Version <= expectedFloor,
            $"host reference {reference.Name} {reference.Version} exceeds declared floor {expectedFloor}"));
    }

    private static HashSet<string> GetDllNames(ZipArchive zip)
    {
        return zip.Entries
            .Where(e => e.FullName.EndsWith(".dll", StringComparison.OrdinalIgnoreCase))
            .Select(e => e.FullName)
            .ToHashSet(StringComparer.OrdinalIgnoreCase);
    }

    private static PluginManifest ReadPluginJson(ZipArchive zip)
    {
        ZipArchiveEntry? entry = zip.Entries.FirstOrDefault(e =>
            string.Equals(e.FullName, "plugin.json", StringComparison.OrdinalIgnoreCase));

        Assert.NotNull(entry);

        using Stream stream = entry!.Open();
        PluginManifest? manifest = JsonSerializer.Deserialize<PluginManifest>(stream, new JsonSerializerOptions
        {
            PropertyNameCaseInsensitive = true
        });

        Assert.NotNull(manifest);
        return manifest!;
    }

    private sealed record PluginManifest(string? Main, string? MinHostVersion);
}
