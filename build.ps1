<#
.SYNOPSIS
  Builds and packages the Unreal Multi-User Server for Linux, ready to
  hand to the Dockerfile in this repo.

.DESCRIPTION
  Runs the full pipeline: clone the engine source branch, run Setup,
  generate project files, build the UnrealMultiUserServer target for
  Linux, then stage the minimal set of files the Dockerfile needs
  (binary, core libs, ICU data, the Concert/UdpMessaging/SQLiteCore
  plugins, and a DefaultEngine.ini).

  Requires: a GitHub account linked to your Epic Games account and a
  member of the EpicGames GitHub org (see
  https://www.unrealengine.com/en-US/ue-on-github), git, Visual Studio
  2022 Build Tools (C++ workload), and Epic's Linux cross-compile
  toolchain (Setup instructions:
  https://dev.epicgames.com/documentation/en-us/unreal-engine/linux-development-requirements-for-unreal-engine).

.PARAMETER Branch
  The engine branch/tag to build, e.g. "5.7" or "5.8". Must match the
  engine version your Editor and every connecting client use.

.PARAMETER EngineRoot
  Where to clone the engine source. Defaults to a sibling directory
  named UnrealEngine-<Branch>. Large: budget 100GB+ free space.

.PARAMETER ToolchainRoot
  Path to Epic's Linux cross-compile toolchain (the folder containing
  the v2x_clang-* directory). Sets LINUX_MULTIARCH_ROOT for the build.

.PARAMETER OutputDir
  Where to stage the packaged Engine/ folder this Dockerfile expects.
  Defaults to .\dist relative to this script.

.PARAMETER SkipClone
  Skip the clone/Setup step if you've already got a built engine
  checkout at -EngineRoot and just want to re-run packaging.

.EXAMPLE
  .\build.ps1 -Branch 5.8 -ToolchainRoot "D:\UnrealToolchains\v26_clang-20.1.8-rockylinux8"
#>
param(
  [Parameter(Mandatory = $true)]
  [string]$Branch,

  [string]$EngineRoot = "$PSScriptRoot\..\UnrealEngine-$Branch",

  [Parameter(Mandatory = $true)]
  [string]$ToolchainRoot,

  [string]$OutputDir = "$PSScriptRoot\dist",

  [switch]$SkipClone
)

$ErrorActionPreference = "Stop"

function Step($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }

if (-not (Test-Path $ToolchainRoot)) {
  throw "Toolchain not found at $ToolchainRoot. Download it from the table at " +
        "https://dev.epicgames.com/documentation/en-us/unreal-engine/linux-development-requirements-for-unreal-engine"
}
$env:LINUX_MULTIARCH_ROOT = $ToolchainRoot

if (-not $SkipClone) {
  if (Test-Path $EngineRoot) {
    Write-Host "EngineRoot already exists at $EngineRoot, skipping clone."
  } else {
    Step "Cloning UnrealEngine branch $Branch"
    git clone --branch $Branch --single-branch --depth 1 `
      https://github.com/EpicGames/UnrealEngine.git $EngineRoot
  }

  Step "Running Setup.bat (--force, to skip the interactive optional-components prompt)"
  Push-Location $EngineRoot
  & ".\Setup.bat" --force
  if ($LASTEXITCODE -ne 0) { throw "Setup.bat failed with exit code $LASTEXITCODE" }

  Step "Generating project files"
  & ".\GenerateProjectFiles.bat"
  if ($LASTEXITCODE -ne 0) { throw "GenerateProjectFiles.bat failed with exit code $LASTEXITCODE" }
  Pop-Location
}

Step "Building UnrealMultiUserServer for Linux (this is the slow step)"
Push-Location $EngineRoot
& ".\Engine\Build\BatchFiles\Build.bat" UnrealMultiUserServer Linux Development
if ($LASTEXITCODE -ne 0) { throw "Build.bat failed with exit code $LASTEXITCODE" }
Pop-Location

Step "Packaging into $OutputDir"
$src = "$EngineRoot\Engine"
$dst = "$OutputDir\Engine"
Remove-Item -Recurse -Force $OutputDir -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path "$dst\Binaries\Linux" | Out-Null
New-Item -ItemType Directory -Force -Path "$dst\Config" | Out-Null
New-Item -ItemType Directory -Force -Path "$dst\Content" | Out-Null
New-Item -ItemType Directory -Force -Path "$dst\Programs\UnrealMultiUserServer\Config" | Out-Null

Copy-Item "$src\Binaries\Linux\UnrealMultiUserServer" "$dst\Binaries\Linux\" -Force
Copy-Item "$src\Binaries\Linux\*.so" "$dst\Binaries\Linux\" -Force -ErrorAction SilentlyContinue
robocopy "$src\Config" "$dst\Config" /E /NFL /NDL /NJH /NJS | Out-Null
robocopy "$src\Content\Internationalization" "$dst\Content\Internationalization" /E /NFL /NDL /NJH /NJS | Out-Null

# The set of plugins actually needed to run a Multi-User session over
# UDP: Concert itself, sync (client<->server data flow), the UDP
# transport, and SQLite (session storage). QuicMessaging is
# deliberately excluded -- see DefaultEngine.ini.template.
$plugins = @(
  "Plugins\Developer\Concert\ConcertMain",
  "Plugins\Developer\Concert\ConcertSync\ConcertSyncCore",
  "Plugins\Developer\Concert\ConcertSync\ConcertSyncServer",
  "Plugins\Messaging\UdpMessaging",
  "Plugins\Runtime\Database\SQLiteCore"
)
foreach ($p in $plugins) {
  New-Item -ItemType Directory -Force -Path "$dst\$p\Binaries\Linux" | Out-Null
  Copy-Item "$src\$p\*.uplugin" "$dst\$p\" -Force
  Copy-Item "$src\$p\Binaries\Linux\*.so" "$dst\$p\Binaries\Linux\" -Force
}

Copy-Item "$PSScriptRoot\DefaultEngine.ini.template" `
  "$dst\Programs\UnrealMultiUserServer\Config\DefaultEngine.ini" -Force

Step "Done"
Write-Host "Packaged build is at: $dst"
Write-Host "Next steps:"
Write-Host "  1. Edit $dst\Programs\UnrealMultiUserServer\Config\DefaultEngine.ini and set ServerName."
Write-Host "  2. Copy this repo's Dockerfile, entrypoint.sh, docker-compose.yml, and .env (from .env.example)"
Write-Host "     next to the Engine\ folder on your deployment target."
Write-Host "  3. cp -r `"$dst`" <target>/Engine   (or tar it up and scp/rsync it over)"
Write-Host "  4. docker compose up -d --build"
