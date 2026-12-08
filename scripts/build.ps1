<#
.SYNOPSIS
  Builds EZGG Multi-Stream Chat (Full and Lite) ready for the installers.

.DESCRIPTION
  Run from a Visual Studio x64 developer PowerShell (cl, lib, dumpbin, rc,
  cvtres, cmake) with Go installed.

  1. The OBS plugin DLL, built against the OBS version in deps.json (the oldest
     one it supports, so it loads in that OBS and every newer one):
       - headers from the OBS source at that tag
       - import libs made from that release's obs.dll / obs-frontend-api.dll
       - Qt from the obs-deps release OBS pins for that tag (hash-checked)
  2. EZ Chat (ez-chat.exe) from the EZ-Broadcast checkout, twice:
       Full  -ldflags "-X main.product=plugin"
       Lite  the same plus -tags lite (no on-stream alerts)
  3. Stages each edition the way OBS wants a plugin in
     %ProgramData%\obs-studio\plugins:
       build/stage/<edition>/ezgg-multi-stream-chat/bin/64bit/ezgg-multi-stream-chat.dll
       build/stage/<edition>/ezgg-multi-stream-chat/data/ez-chat/ez-chat.exe
       build/stage/full/ezgg-multi-stream-chat/data/overlays/alerts/  (EZ alert animations)
#>
param(
  [string]$Version = '0.0.0-dev',
  # A checkout of TheMishez/EZ-Broadcast (for ez-chat/, overlays/ and the icon)
  [Parameter(Mandatory)][string]$EzBroadcast
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Root  = Split-Path -Parent $PSScriptRoot
$Build = Join-Path $Root 'build'
$Cache = Join-Path $Build 'cache'
$Deps  = Get-Content (Join-Path $Root 'deps.json') -Raw | ConvertFrom-Json
$ObsTag = $Deps.obs.tag
$EzBroadcast = (Resolve-Path $EzBroadcast).Path
$Icon = Join-Path $EzBroadcast 'branding/ezgg-live.ico'

foreach ($tool in 'cl', 'lib', 'dumpbin', 'rc', 'cvtres', 'cmake', 'go', 'git') {
  if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
    throw "'$tool' not found. Run this from a Visual Studio x64 developer PowerShell with Go installed."
  }
}
if (-not (Test-Path (Join-Path $EzBroadcast 'ez-chat/go.mod'))) { throw "$EzBroadcast isn't an EZ-Broadcast checkout" }
New-Item -ItemType Directory -Force $Cache | Out-Null

function Get-Verified($url, $file, $sha) {
  if (-not (Test-Path $file)) {
    Write-Host "  downloading $(Split-Path -Leaf $file)"
    Invoke-WebRequest -Uri $url -OutFile $file -Headers @{ 'User-Agent' = 'ezgg-multi-stream-chat-build' }
  }
  $got = (Get-FileHash $file -Algorithm SHA256).Hash.ToLower()
  if ($got -ne $sha.ToLower()) {
    Remove-Item $file -Force
    throw "SHA256 mismatch for $(Split-Path -Leaf $file): expected $sha, got $got"
  }
  return $file
}

# "1.2.3" / "0.0.0-dev" -> 1,2,3,0 for Windows version resources
function Get-VersionParts($v) {
  $nums = @(([regex]::Matches($v, '\d+') | Select-Object -First 3 | ForEach-Object { [int]$_.Value }))
  while ($nums.Count -lt 3) { $nums += 0 }
  return $nums + 0
}

# ---------------------------------------------------------------- 1. plugin DLL
Write-Host "Plugin (built against OBS $ObsTag)"

$src = Join-Path $Cache "obs-src-$ObsTag"
if (-not (Test-Path (Join-Path $src 'libobs/obs-module.h'))) {
  if (Test-Path $src) { Remove-Item $src -Recurse -Force }
  Write-Host "  fetching OBS $ObsTag headers"
  git clone --quiet --depth 1 --branch $ObsTag --filter=blob:none --sparse https://github.com/obsproject/obs-studio.git $src
  if ($LASTEXITCODE) { throw "git clone of obs-studio $ObsTag failed" }
  git -C $src sparse-checkout set libobs UI/obs-frontend-api frontend/api
  if ($LASTEXITCODE) { throw "sparse checkout failed" }
}

# Qt: the obs-deps build OBS pins for this tag. OBS 30 lists it in buildspec.json,
# OBS 31+ in CMakePresets.json.
$qt = $null
$spec = Join-Path $src 'buildspec.json'
if (Test-Path $spec) { $qt = (Get-Content $spec -Raw | ConvertFrom-Json).dependencies.qt6 }
if (-not $qt) {
  $presets = Get-Content (Join-Path $src 'CMakePresets.json') -Raw | ConvertFrom-Json
  $qt = (($presets.configurePresets | Where-Object name -eq 'dependencies').vendor.'obsproject.com/obs-studio'.dependencies).qt6
}
if (-not $qt) { throw "Couldn't find OBS $ObsTag's Qt version" }
$qtRev = if ($qt.revision -and $qt.revision.'windows-x64') { "-v$($qt.revision.'windows-x64')" } else { '' }
$qtZipName = "windows-deps-qt6-$($qt.version)-x64$qtRev.zip"
$qtZip = Get-Verified "$($qt.baseUrl)/$($qt.version)/$qtZipName" (Join-Path $Cache $qtZipName) $qt.hashes.'windows-x64'
$qtDir = Join-Path $Cache "qt6-$($qt.version)"
if (-not (Test-Path (Join-Path $qtDir 'lib/cmake/Qt6/Qt6Config.cmake'))) {
  Write-Host "  extracting Qt $($qt.version)"
  if (Test-Path $qtDir) { Remove-Item $qtDir -Recurse -Force }
  Expand-Archive $qtZip $qtDir
}

# Import libs for the two C APIs the plugin calls, from that OBS release's DLLs
$obsZip = Get-Verified $Deps.obs.zip (Join-Path $Cache "OBS-Studio-$ObsTag.zip") $Deps.obs.sha256
$libDir = Join-Path $Build 'obs-libs'
New-Item -ItemType Directory -Force $libDir | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($obsZip)
try {
  foreach ($name in 'obs', 'obs-frontend-api') {
    $entry = $zip.Entries | Where-Object FullName -eq "bin/64bit/$name.dll"
    if (-not $entry) { throw "$name.dll isn't in the OBS $ObsTag zip" }
    $dll = Join-Path $libDir "$name.dll"
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $dll, $true)
    $exports = dumpbin /nologo /exports $dll | ForEach-Object {
      if ($_ -match '^\s+\d+\s+[0-9A-Fa-f]+\s+[0-9A-Fa-f]{8}\s+(\S+)') { $Matches[1] }
    }
    if (@($exports).Count -lt 10) { throw "Couldn't read exports from $dll" }
    $def = Join-Path $libDir "$name.def"
    Set-Content $def -Encoding ascii -Value (@("LIBRARY $name.dll", 'EXPORTS') + ($exports | ForEach-Object { "  $_" }))
    lib /nologo /machine:x64 "/def:$def" "/out:$(Join-Path $libDir "$name.lib")" | Out-Null
    if ($LASTEXITCODE) { throw "lib.exe failed for $name" }
  }
} finally {
  $zip.Dispose()
}

$bdir = Join-Path $Build 'plugin'
cmake -S $Root -B $bdir -G 'NMake Makefiles' -DCMAKE_BUILD_TYPE=Release `
  "-DCMAKE_PREFIX_PATH=$qtDir" "-DOBS_SOURCE_DIR=$src" "-DOBS_LIB_DIR=$libDir" "-DPLUGIN_VERSION=$Version"
if ($LASTEXITCODE) { throw "cmake configure failed" }
cmake --build $bdir
if ($LASTEXITCODE) { throw "plugin build failed" }
$dllOut = Join-Path $bdir 'ezgg-multi-stream-chat.dll'

# ---------------------------------------------------------------- 2. EZ Chat
$ezChat = Join-Path $EzBroadcast 'ez-chat'

# Icon + version info (Task Manager shows "EZ Chat (EZGG Multi-Stream Chat)")
$v = Get-VersionParts $Version
$rcFile = Join-Path $Build 'ez-chat.rc'
$res = Join-Path $Build 'ez-chat.res'
Set-Content $rcFile -Encoding ascii -Value @"
#include <winver.h>
1 ICON "$($Icon -replace '\\', '/')"
1 VERSIONINFO
 FILEVERSION $($v -join ',')
 PRODUCTVERSION $($v -join ',')
 FILEOS VOS_NT_WINDOWS32
 FILETYPE VFT_APP
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904B0"
    BEGIN
      VALUE "CompanyName", "EZGGco"
      VALUE "FileDescription", "EZ Chat (EZGG Multi-Stream Chat)"
      VALUE "ProductName", "EZGG Multi-Stream Chat"
      VALUE "FileVersion", "$($v[0..2] -join '.')"
      VALUE "ProductVersion", "$($v[0..2] -join '.')"
      VALUE "OriginalFilename", "ez-chat.exe"
      VALUE "LegalCopyright", "EZGGco"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
"@
rc /nologo /fo $res $rcFile
if ($LASTEXITCODE) { throw "rc.exe failed" }
$syso = Join-Path $ezChat 'rsrc_windows_amd64.syso'
cvtres /nologo /machine:x64 "/out:$syso" $res
if ($LASTEXITCODE) { throw "cvtres.exe failed" }
# cvtres adds absolute marker symbols (@comp.id). Go's linker only skips @feat.00 and
# fails on the rest with "sectnum < 0!", so mark them IMAGE_SYM_DEBUG (-2), which it ignores.
$b = [IO.File]::ReadAllBytes($syso)
$symPtr = [BitConverter]::ToUInt32($b, 8)
$symCount = [BitConverter]::ToUInt32($b, 12)
$i = 0
while ($i -lt $symCount) {
  $o = $symPtr + 18 * $i
  $name = [Text.Encoding]::ASCII.GetString($b, $o, 8).TrimEnd([char]0)
  if ([BitConverter]::ToInt16($b, $o + 12) -eq -1 -and $name -ne '@feat.00') {
    $b[$o + 12] = 0xFE; $b[$o + 13] = 0xFF
  }
  $i += 1 + $b[$o + 17]
}
[IO.File]::WriteAllBytes($syso, $b)

$editions = @{ full = @(); lite = @('-tags', 'lite') }
foreach ($ed in 'full', 'lite') {
  Write-Host "EZ Chat ($ed)"
  $plugin = Join-Path $Build "stage/$ed/ezgg-multi-stream-chat"
  if (Test-Path $plugin) { Remove-Item $plugin -Recurse -Force }
  New-Item -ItemType Directory -Force (Join-Path $plugin 'bin/64bit'), (Join-Path $plugin 'data/ez-chat') | Out-Null
  Copy-Item $dllOut (Join-Path $plugin 'bin/64bit')

  Push-Location $ezChat
  try {
    $env:GOOS = 'windows'; $env:GOARCH = 'amd64'
    $flags = $editions[$ed]
    go build -trimpath @flags -ldflags "-H windowsgui -s -w -X main.version=$Version -X main.product=plugin" `
      -o (Join-Path $plugin 'data/ez-chat/ez-chat.exe') .
    if ($LASTEXITCODE) { throw "go build ($ed) failed" }
  } finally {
    Pop-Location
  }
  if ($ed -eq 'full') {
    New-Item -ItemType Directory -Force (Join-Path $plugin 'data/overlays') | Out-Null
    Copy-Item (Join-Path $EzBroadcast 'overlays/alerts') (Join-Path $plugin 'data/overlays/alerts') -Recurse
  }
  Write-Host "  staged build/stage/$ed"
}
Remove-Item $syso -Force
Write-Host "Done."
