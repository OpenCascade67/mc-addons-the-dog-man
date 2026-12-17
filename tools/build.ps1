<#
  Builds dist/TheDogMan-<version>.mcaddon from packs/BP and packs/RP.

  1. Regenerates models, textures and icons (tools/generate-art.ps1) unless -SkipArt is given.
  2. Checks that every .json file parses and that each geometry/texture/entity is wired up.
  3. Zips both packs into one .mcaddon named after the pack version (forward-slash paths,
     so it imports on every platform), and points the README download link at it.

  Usage:  powershell -ExecutionPolicy Bypass -File tools/build.ps1
#>
param([switch]$SkipArt)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$BP = Join-Path $Root 'packs/BP'
$RP = Join-Path $Root 'packs/RP'

if (-not $SkipArt) { & (Join-Path $PSScriptRoot 'generate-art.ps1') -Root $Root }

Write-Host 'Checking JSON files:'
$errors = @()
$json = Get-ChildItem -Path $BP, $RP -Recurse -Filter *.json
foreach ($f in $json) {
    try { [System.IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json | Out-Null }
    catch { $errors += "$($f.FullName): $($_.Exception.Message)" }
}
Write-Host "  $($json.Count) files parsed"

# Every behavior entity needs a client entity, geometry and texture.
foreach ($e in Get-ChildItem "$BP/entities" -Filter *.json) {
    $name = $e.BaseName
    foreach ($need in @("$RP/entity/$name.entity.json", "$RP/models/entity/$name.geo.json", "$RP/textures/entity/dogman/$name.png")) {
        if (-not (Test-Path $need)) { $errors += "Missing for ${name}: $need" }
    }
    $lang = Get-Content "$RP/texts/en_US.lang" -Raw
    if ($lang -notmatch [regex]::Escape("entity.dogman:$name.name=")) { $errors += "Missing name for $name in en_US.lang" }
}
# Every animation used by a client entity must exist.
$anims = (Get-Content "$RP/animations/dogman.animation.json" -Raw | ConvertFrom-Json).animations.PSObject.Properties.Name
foreach ($ce in Get-ChildItem "$RP/entity" -Filter *.json) {
    $desc = (Get-Content $ce.FullName -Raw | ConvertFrom-Json).'minecraft:client_entity'.description
    foreach ($a in $desc.animations.PSObject.Properties) {
        if ($a.Value -like 'animation.dogman.*' -and $anims -notcontains $a.Value) { $errors += "$($ce.Name): unknown animation $($a.Value)" }
    }
}

# Versions: both packs, their modules and the links between them must all carry the same version,
# or Minecraft keeps (or refuses) the older copy.
$bpMan = Get-Content "$BP/manifest.json" -Raw | ConvertFrom-Json
$rpMan = Get-Content "$RP/manifest.json" -Raw | ConvertFrom-Json
$version = $bpMan.header.version -join '.'
$found = @(
    @{ what = 'BP header'; v = $bpMan.header.version },
    @{ what = 'RP header'; v = $rpMan.header.version }
)
foreach ($m in $bpMan.modules) { $found += @{ what = "BP $($m.type) module"; v = $m.version } }
foreach ($m in $rpMan.modules) { $found += @{ what = "RP $($m.type) module"; v = $m.version } }
foreach ($d in $bpMan.dependencies) { if ($d.uuid) { $found += @{ what = 'BP -> RP dependency'; v = $d.version } } }
foreach ($d in $rpMan.dependencies) { if ($d.uuid) { $found += @{ what = 'RP -> BP dependency'; v = $d.version } } }
foreach ($f in $found) {
    if (($f.v -join '.') -ne $version) { $errors += "$($f.what) is version $($f.v -join '.'), expected $version" }
}
Write-Host "  Pack version $version"

if ($errors.Count -gt 0) {
    $errors | ForEach-Object { Write-Host "  ERROR $_" -ForegroundColor Red }
    throw "Build failed with $($errors.Count) error(s)."
}
Write-Host '  All checks passed'

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$dist = Join-Path $Root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
# The version is in the file name, so every release has a new download address: browsers and
# GitHub's cache can never hand out an older build under the same name.
$fileName = "TheDogMan-$version.mcaddon"
$out = Join-Path $dist $fileName
Get-ChildItem $dist -Filter *.mcaddon | Remove-Item -Force

$zip = [System.IO.Compression.ZipFile]::Open($out, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($pack in @(@{ src = $BP; dst = 'TheDogMan_BP' }, @{ src = $RP; dst = 'TheDogMan_RP' })) {
        $srcDir = (Resolve-Path $pack.src).Path
        foreach ($file in Get-ChildItem $srcDir -Recurse -File) {
            $rel = $file.FullName.Substring($srcDir.Length).TrimStart('\', '/') -replace '\\', '/'
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, "$($pack.dst)/$rel", [System.IO.Compression.CompressionLevel]::Optimal)
        }
    }
}
finally { $zip.Dispose() }

$size = [Math]::Round((Get-Item $out).Length / 1KB, 1)
Write-Host "Built $out ($size KB)"

# Point the README's download link at this build.
$readmePath = Join-Path $Root 'README.md'
$readme = [System.IO.File]::ReadAllText($readmePath)
$downloadUrl = "https://github.com/OpenCascade67/mc-addons-the-dog-man/raw/main/dist/$fileName"
$arrow = [string][char]0x2B07  # kept out of the source text: PowerShell 5.1 reads this file as ANSI
$updated = [regex]::Replace($readme, '\[[^\]]*\]\(https://github\.com/OpenCascade67/mc-addons-the-dog-man/raw/main/dist/[^)]*\.mcaddon\)',
    "[$arrow Download $fileName]($downloadUrl)")
if ($updated -ne $readme) {
    [System.IO.File]::WriteAllText($readmePath, $updated, (New-Object System.Text.UTF8Encoding $false))
    Write-Host "Updated README download link to $fileName"
}
