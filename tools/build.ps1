<#
  Builds dist/TheDogMan.mcaddon from packs/BP and packs/RP.

  1. Regenerates models, textures and icons (tools/generate-art.ps1) unless -SkipArt is given.
  2. Checks that every .json file parses and that each geometry/texture/entity is wired up.
  3. Zips both packs into one .mcaddon (forward-slash paths, so it imports on every platform).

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

if ($errors.Count -gt 0) {
    $errors | ForEach-Object { Write-Host "  ERROR $_" -ForegroundColor Red }
    throw "Build failed with $($errors.Count) error(s)."
}
Write-Host '  All checks passed'

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$dist = Join-Path $Root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$out = Join-Path $dist 'TheDogMan.mcaddon'
if (Test-Path $out) { Remove-Item $out -Force }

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
