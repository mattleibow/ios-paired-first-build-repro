# iOS first paired build deletes `obj/` in the middle of Build

Minimal repro for a Windows → Mac (Pair to Mac / remote build) iOS issue. On the **first** paired build of a project, `_VerifyBuildSignature` runs `Clean` **inside** the running Build, which deletes `$(IntermediateOutputPath)` and `$(OutputPath)`. Any target that ran earlier in that same build and created files or folders under `obj/` loses them, and run-once targets are not re-run.

The MAUI Blazor Hybrid symptom is `MSB4018` with `DirectoryNotFoundException` from the Static Web Assets tasks.

| | Link |
|---|---|
| Original MAUI report | [dotnet/maui#31369](https://github.com/dotnet/maui/issues/31369) |
| MAUI workaround PR | [dotnet/maui#41878](https://github.com/dotnet/maui/pull/41878) |
| macios issue | [dotnet/macios#27832](https://github.com/dotnet/macios/issues/27832) |
| macios fix PR | [dotnet/macios#27834](https://github.com/dotnet/macios/pull/27834) |

## Projects

- **`IosRepro/`** (no MAUI): a plain `dotnet new ios` app with two tiny targets.
  - `PrepareGeneratedDir` creates `obj/.../generated`.
  - `UseGeneratedDir` runs before `CoreCompile` and fails if that directory is missing.
  - This is the simplest demonstration for the iOS team.
- **`BlazorRepro/`**: an unmodified `dotnet new maui-blazor` app (MAUI 11.0.20). It shows the real-world symptom from #31369.

## Requirements

- Windows with .NET SDK 11.0.1xx and the iOS workload (tested with 27.2.11039). The MAUI workload is only needed for `BlazorRepro`.
- A Mac with Xcode (tested with Xcode 27.2) and Remote Login enabled.
- A Pair to Mac SSH key at `%LOCALAPPDATA%\maui\iOS\PairToMac\Settings\id_xma`, authorized on the Mac. If the Mac has never been paired, pass `-ServerPassword` once instead.

## Repro

```powershell
# Plain iOS app (no MAUI): FAILS
./repro.ps1 -Project Ios -ServerAddress <mac-ip> -ServerUser <mac-user>

# MAUI Blazor Hybrid: FAILS with MSB4018
./repro.ps1 -Project Blazor -ServerAddress <mac-ip> -ServerUser <mac-user>

# MAUI Blazor Hybrid + the dotnet/maui#41878 workaround: PASSES
./repro.ps1 -Project Blazor -ServerAddress <mac-ip> -ServerUser <mac-user> -MauiWorkaround
```

`repro.ps1` does three things:

1. Deletes `bin/` and `obj/`, which makes this a first build with no build signature.
2. Runs `dotnet build -t:<early-target>;Build` against the Mac.
3. Writes a binlog next to the script.

The early target stands in for the work Visual Studio does in the same build before `Build`:

- `PrepareGeneratedDir` for `IosRepro`.
- `ResolveStaticWebAssetsConfiguration` for `BlazorRepro`.

A plain `dotnet build` (no early target) passes, which is why the issue is usually only seen from Visual Studio.

### Actual

`IosRepro`:

```
REPRO: created obj\Debug\net11.0-ios\iossimulator-arm64\generated
...
error : REPRO: obj\Debug\net11.0-ios\iossimulator-arm64\generated was created earlier in this build but has been deleted. _VerifyBuildSignature ran Clean in the middle of Build (dotnet/macios#27832).
```

The binlog shows `Removing directory "obj\Debug\net11.0-ios\iossimulator-arm64\"` under `_VerifyBuildSignature` → `Clean` → `_CleanMacBuild`. After that, `Target "PrepareGeneratedDir" skipped. Previously built successfully.`

`BlazorRepro` (net11; net10 fails the same way in `GenerateStaticWebAssetsPropsFile`):

```
error MSB4018: The "GeneratePackageAssetsManifestFile" task failed unexpectedly.
System.IO.DirectoryNotFoundException: Could not find a part of the path '...\obj\Debug\net11.0-ios\iossimulator-arm64\staticwebassets\BlazorRepro.PackageAssets.json'.
```

### Expected

Both builds succeed. A first paired build shouldn't delete local outputs that the current build has already produced.

## Cause

- `Xamarin.Messaging.targets` puts `_VerifyBuildSignature` in `BuildDependsOn`.
- With no valid `obj/.../build-signature/signature`, which is always the case on a first build, it calls `<MSBuild Projects="$(MSBuildProjectFile)" Targets="Clean" />`.
- `_CleanMacBuild` (`Xamarin.iOS.Windows.After.targets`) then runs `RemoveDir` on `$(OutputPath);$(IntermediateOutputPath)` both on the Mac and locally.
- The MSBuild call reuses the same project instance, so targets that already ran (for example `ResolveStaticWebAssetsConfiguration`, the only target that creates `obj/.../staticwebassets/`) are skipped afterwards and do not recreate what was deleted.

## Fixes

- **macios** ([#27834](https://github.com/dotnet/macios/pull/27834)): on the first paired build, clean only the Mac side and keep local outputs.
- **MAUI workaround** ([#41878](https://github.com/dotnet/maui/pull/41878)): recreate the Static Web Assets intermediate directory before `GenerateStaticWebAssetsPackFiles`. See [`workaround/MauiWorkaround.targets`](workaround/MauiWorkaround.targets).
