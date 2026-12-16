<#
  First paired (Windows -> Mac) build repro for dotnet/macios#27832 and dotnet/maui#31369.

    ./repro.ps1 -Project Ios    -ServerAddress <mac-ip> -ServerUser <mac-user>
    ./repro.ps1 -Project Blazor -ServerAddress <mac-ip> -ServerUser <mac-user>
    ./repro.ps1 -Project Blazor -ServerAddress <mac-ip> -ServerUser <mac-user> -MauiWorkaround

  Uses the normal Pair to Mac SSH key (%LOCALAPPDATA%\maui\iOS\PairToMac\Settings\id_xma).
  Add -ServerPassword <pwd> if the Mac has never been paired from this PC.
#>
param(
    [ValidateSet('Ios', 'Blazor')] [string] $Project = 'Ios',
    [Parameter(Mandatory)] [string] $ServerAddress,
    [Parameter(Mandatory)] [string] $ServerUser,
    [string] $ServerPassword,
    [string] $RuntimeIdentifier = 'iossimulator-arm64',
    [switch] $MauiWorkaround
)
$ErrorActionPreference = 'Stop'
$dir = Join-Path $PSScriptRoot "$($Project)Repro"
$proj = Join-Path $dir "$($Project)Repro.csproj"

# This is a first-build problem: remove all local outputs, including obj\...\build-signature\,
# so _VerifyBuildSignature finds no valid signature and runs Clean mid-Build.
Remove-Item -Recurse -Force (Join-Path $dir 'bin'), (Join-Path $dir 'obj') -ErrorAction SilentlyContinue

# An earlier target in the same build creates a directory under obj\ before Build.
# Visual Studio does the equivalent before Build; a plain command-line Build doesn't.
$first = if ($Project -eq 'Ios') { 'PrepareGeneratedDir' } else { 'ResolveStaticWebAssetsConfiguration' }

$buildArgs = @(
    'build', $proj, '-f', 'net11.0-ios', '-c', 'Debug', '-r', $RuntimeIdentifier,
    "-t:$first;Build",
    "-p:ServerAddress=$ServerAddress", "-p:ServerUser=$ServerUser",
    "-bl:$(Join-Path $PSScriptRoot "$Project$(if ($MauiWorkaround) { '-workaround' }).binlog")"
)
if ($ServerPassword) { $buildArgs += "-p:ServerPassword=$ServerPassword" }
if ($MauiWorkaround) { $buildArgs += '-p:ApplyMauiWorkaround=true' }

dotnet @buildArgs
exit $LASTEXITCODE

