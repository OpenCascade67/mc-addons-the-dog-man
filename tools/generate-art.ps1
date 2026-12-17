<#
  Generates the entity models (.geo.json), entity textures, item texture, pack icons and
  preview images for "The Dog Man" addon from the hand-drawn designs.

  Every model is a list of bones made of cubes. Each cube face gets a base colour plus
  optional pixel details (eyes, badges, stripes). Faces are packed into one texture per
  entity and written out with per-face UVs, so the geometry and texture always match.

  Usage:  powershell -ExecutionPolicy Bypass -File tools/generate-art.ps1
#>
param([string]$Root)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
Add-Type -AssemblyName System.Drawing
$inv = [System.Globalization.CultureInfo]::InvariantCulture

$RP = Join-Path $Root 'packs/RP'
$BP = Join-Path $Root 'packs/BP'
$PreviewDir = Join-Path $Root 'docs/previews'
foreach ($d in @("$RP/models/entity", "$RP/textures/entity/dogman", "$RP/textures/items/dogman", $BP, $PreviewDir)) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}

# ---------------------------------------------------------------- helpers

function HexColor([string]$hex) {
    if ($hex -eq 'none') { return [System.Drawing.Color]::FromArgb(0, 0, 0, 0) }
    $h = $hex.TrimStart('#')
    return [System.Drawing.Color]::FromArgb(255,
        [Convert]::ToInt32($h.Substring(0, 2), 16),
        [Convert]::ToInt32($h.Substring(2, 2), 16),
        [Convert]::ToInt32($h.Substring(4, 2), 16))
}

function Shade([System.Drawing.Color]$c, [double]$f) {
    if ($c.A -eq 0) { return $c }
    $r = [Math]::Max(0, [Math]::Min(255, [int]($c.R * $f)))
    $g = [Math]::Max(0, [Math]::Min(255, [int]($c.G * $f)))
    $b = [Math]::Max(0, [Math]::Min(255, [int]($c.B * $f)))
    return [System.Drawing.Color]::FromArgb($c.A, $r, $g, $b)
}

function Num($v) { return ([double]$v).ToString('0.###', $inv) }
function Arr($a) { return '[' + ((@($a) | ForEach-Object { Num $_ }) -join ', ') + ']' }

# Face paint: base colour, list of details, outline on/off.
function F([string]$c, $px = @(), [bool]$o = $true) { return @{ c = $c; px = @($px); o = $o } }
# Detail: filled rectangle in face-local pixels (x right, y down).
function Rx([int]$x, [int]$y, [int]$w, [int]$h, [string]$c) { return @{ kind = 'rect'; x = $x; y = $y; w = $w; h = $h; c = $c } }
# Detail: pixel pattern, 'X' = colour, anything else = untouched.
function P([int]$x, [int]$y, [string]$c, [string[]]$rows) { return @{ kind = 'pat'; x = $x; y = $y; c = $c; rows = $rows } }
function Cube($o, $s, $def, $faces = @{}) { return @{ o = $o; s = $s; def = $def; faces = $faces } }
function Bone([string]$name, [string]$parent, $pivot, $cubes = @(), $rot = $null) {
    return @{ name = $name; parent = $parent; pivot = $pivot; cubes = @($cubes); rot = $rot }
}

$FaceOrder = @('north', 'east', 'south', 'west', 'up', 'down')

function FaceSize($cube, [string]$face) {
    $s = $cube.s
    if ($face -eq 'north' -or $face -eq 'south') { $w = $s[0]; $h = $s[1] }
    elseif ($face -eq 'east' -or $face -eq 'west') { $w = $s[2]; $h = $s[1] }
    else { $w = $s[0]; $h = $s[2] }
    return @([int][Math]::Ceiling($w), [int][Math]::Ceiling($h))
}

function Paint-Face($bmp, $it, $rnd) {
    $p = $it.paint
    $base = HexColor $p.c
    for ($i = 0; $i -lt $it.w; $i++) {
        for ($j = 0; $j -lt $it.h; $j++) {
            $col = $base
            if ($base.A -gt 0) { $col = Shade $base (1 + ($rnd.NextDouble() - 0.5) * 0.12) }
            $bmp.SetPixel($it.u + $i, $it.v + $j, $col)
        }
    }
    foreach ($d in $p.px) {
        $dc = HexColor $d.c
        if ($d.kind -eq 'rect') {
            for ($i = $d.x; $i -lt $d.x + $d.w; $i++) {
                for ($j = $d.y; $j -lt $d.y + $d.h; $j++) {
                    if ($i -ge 0 -and $j -ge 0 -and $i -lt $it.w -and $j -lt $it.h) {
                        $c2 = $dc
                        if ($dc.A -gt 0 -and $dc.R + $dc.G + $dc.B -gt 120) { $c2 = Shade $dc (1 + ($rnd.NextDouble() - 0.5) * 0.08) }
                        $bmp.SetPixel($it.u + $i, $it.v + $j, $c2)
                    }
                }
            }
        }
        else {
            for ($j = 0; $j -lt $d.rows.Count; $j++) {
                $row = $d.rows[$j]
                for ($i = 0; $i -lt $row.Length; $i++) {
                    if ($row[$i] -eq 'X') {
                        $x = $d.x + $i; $y = $d.y + $j
                        if ($x -ge 0 -and $y -ge 0 -and $x -lt $it.w -and $y -lt $it.h) { $bmp.SetPixel($it.u + $x, $it.v + $y, $dc) }
                    }
                }
            }
        }
    }
    # Pencil-style outline, like the drawings: darken the border of each face.
    if ($p.o -and $it.w -ge 3 -and $it.h -ge 3) {
        for ($i = 0; $i -lt $it.w; $i++) {
            for ($j = 0; $j -lt $it.h; $j++) {
                if ($i -eq 0 -or $j -eq 0 -or $i -eq $it.w - 1 -or $j -eq $it.h - 1) {
                    $cur = $bmp.GetPixel($it.u + $i, $it.v + $j)
                    $bmp.SetPixel($it.u + $i, $it.v + $j, (Shade $cur 0.72))
                }
            }
        }
    }
}

function Render-View($bmp, $bones, [string]$view, [int]$scale) {
    # Orthographic preview (rotations ignored). front = looking at the north face, side = looking at the east face.
    $cubes = @()
    foreach ($b in $bones) { foreach ($c in $b.cubes) { $cubes += $c } }
    $minX = ($cubes | ForEach-Object { $_.o[0] } | Measure-Object -Minimum).Minimum
    $maxX = ($cubes | ForEach-Object { $_.o[0] + $_.s[0] } | Measure-Object -Maximum).Maximum
    $minZ = ($cubes | ForEach-Object { $_.o[2] } | Measure-Object -Minimum).Minimum
    $maxZ = ($cubes | ForEach-Object { $_.o[2] + $_.s[2] } | Measure-Object -Maximum).Maximum
    $maxY = ($cubes | ForEach-Object { $_.o[1] + $_.s[1] } | Measure-Object -Maximum).Maximum
    $minY = ($cubes | ForEach-Object { $_.o[1] } | Measure-Object -Minimum).Minimum
    if ($view -eq 'front') { $W = $maxX - $minX; $face = 'north'; $sorted = $cubes | Sort-Object { $_.o[2] } -Descending }
    else { $W = $maxZ - $minZ; $face = 'east'; $sorted = $cubes | Sort-Object { $_.o[0] + $_.s[0] } }
    $H = $maxY - $minY
    $img = New-Object System.Drawing.Bitmap ([int][Math]::Ceiling($W * $scale)), ([int][Math]::Ceiling($H * $scale)), ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $gfx = [System.Drawing.Graphics]::FromImage($img)
    $gfx.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $gfx.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::Half
    foreach ($c in $sorted) {
        if (-not $c.uv.ContainsKey($face)) { continue }
        $uv = $c.uv[$face]
        if ($view -eq 'front') { $sx = $maxX - ($c.o[0] + $c.s[0]) } else { $sx = $maxZ - ($c.o[2] + $c.s[2]) }
        $sy = $maxY - ($c.o[1] + $c.s[1])
        $dest = New-Object System.Drawing.RectangleF ([float]($sx * $scale)), ([float]($sy * $scale)), ([float]($uv[2] * $scale)), ([float]($uv[3] * $scale))
        $src = New-Object System.Drawing.RectangleF ([float]$uv[0]), ([float]$uv[1]), ([float]$uv[2]), ([float]$uv[3])
        $gfx.DrawImage($bmp, $dest, $src, [System.Drawing.GraphicsUnit]::Pixel)
    }
    $gfx.Dispose()
    return $img
}

function Build-Model([string]$name, $bones) {
    $items = New-Object System.Collections.ArrayList
    foreach ($b in $bones) {
        foreach ($c in $b.cubes) {
            $c.uv = @{}
            foreach ($fn in $FaceOrder) {
                $sz = FaceSize $c $fn
                if ($sz[0] -le 0 -or $sz[1] -le 0) { continue }
                $paint = $c.def
                if ($c.faces.ContainsKey($fn)) { $paint = $c.faces[$fn] }
                [void]$items.Add(@{ cube = $c; face = $fn; w = $sz[0]; h = $sz[1]; paint = $paint })
            }
        }
    }

    # Shelf-pack all faces into the smallest square-ish power-of-two texture.
    $sorted = @($items | Sort-Object { $_.h }, { $_.w } -Descending)
    $W = 16; $usedH = 0
    foreach ($tryW in @(16, 32, 64, 128, 256, 512)) {
        $W = $tryW; $x = 0; $y = 0; $rowH = 0; $ok = $true
        foreach ($it in $sorted) {
            if ($it.w -gt $W) { $ok = $false; break }
            if ($x + $it.w -gt $W) { $y += $rowH; $x = 0; $rowH = 0 }
            $it.u = $x; $it.v = $y; $x += $it.w
            if ($it.h -gt $rowH) { $rowH = $it.h }
        }
        $usedH = $y + $rowH
        if ($ok -and $usedH -le $W) { break }
    }
    $H = 1; while ($H -lt $usedH) { $H *= 2 }

    $bmp = New-Object System.Drawing.Bitmap $W, $H, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $seed = 0; foreach ($ch in $name.ToCharArray()) { $seed = ($seed * 31 + [int]$ch) % 1000003 }
    $rnd = New-Object System.Random $seed
    foreach ($it in $items) {
        Paint-Face $bmp $it $rnd
        $it.cube.uv[$it.face] = @($it.u, $it.v, $it.w, $it.h)
    }
    $bmp.Save("$RP/textures/entity/dogman/$name.png", [System.Drawing.Imaging.ImageFormat]::Png)

    # Geometry JSON.
    $allCubes = @(); foreach ($b in $bones) { foreach ($c in $b.cubes) { $allCubes += $c } }
    $ext = 0
    foreach ($c in $allCubes) {
        foreach ($k in 0, 2) { $ext = [Math]::Max($ext, [Math]::Abs($c.o[$k])); $ext = [Math]::Max($ext, [Math]::Abs($c.o[$k] + $c.s[$k])) }
        $ext = [Math]::Max($ext, $c.o[1] + $c.s[1])
    }
    $vb = [Math]::Ceiling($ext * 2 / 16) + 1
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('{')
    [void]$sb.AppendLine('  "format_version": "1.12.0",')
    [void]$sb.AppendLine('  "minecraft:geometry": [')
    [void]$sb.AppendLine('    {')
    [void]$sb.AppendLine('      "description": {')
    [void]$sb.AppendLine("        `"identifier`": `"geometry.dogman.$name`",")
    [void]$sb.AppendLine("        `"texture_width`": $W,")
    [void]$sb.AppendLine("        `"texture_height`": $H,")
    [void]$sb.AppendLine("        `"visible_bounds_width`": $vb,")
    [void]$sb.AppendLine("        `"visible_bounds_height`": $vb,")
    [void]$sb.AppendLine("        `"visible_bounds_offset`": [0, $(Num ($vb / 2)), 0]")
    [void]$sb.AppendLine('      },')
    [void]$sb.AppendLine('      "bones": [')
    $bi = 0
    foreach ($b in $bones) {
        $bi++
        [void]$sb.AppendLine('        {')
        $lines = @("          `"name`": `"$($b.name)`"")
        if ($b.parent) { $lines += "          `"parent`": `"$($b.parent)`"" }
        $lines += "          `"pivot`": $(Arr $b.pivot)"
        if ($b.rot) { $lines += "          `"rotation`": $(Arr $b.rot)" }
        if ($b.cubes.Count -gt 0) {
            $cubeJson = @()
            foreach ($c in $b.cubes) {
                $faces = @()
                foreach ($fn in $FaceOrder) {
                    if ($c.uv.ContainsKey($fn)) {
                        $u = $c.uv[$fn]
                        $faces += "                `"$fn`": { `"uv`": [$($u[0]), $($u[1])], `"uv_size`": [$($u[2]), $($u[3])] }"
                    }
                }
                $cubeJson += "            {`n              `"origin`": $(Arr $c.o),`n              `"size`": $(Arr $c.s),`n              `"uv`": {`n" + ($faces -join ",`n") + "`n              }`n            }"
            }
            $lines += "          `"cubes`": [`n" + ($cubeJson -join ",`n") + "`n          ]"
        }
        [void]$sb.AppendLine(($lines -join ",`n"))
        if ($bi -lt $bones.Count) { [void]$sb.AppendLine('        },') } else { [void]$sb.AppendLine('        }') }
    }
    [void]$sb.AppendLine('      ]')
    [void]$sb.AppendLine('    }')
    [void]$sb.AppendLine('  ]')
    [void]$sb.AppendLine('}')
    [System.IO.File]::WriteAllText("$RP/models/entity/$name.geo.json", $sb.ToString().Replace("`r`n", "`n"), (New-Object System.Text.UTF8Encoding $false))

    # Preview: front and side next to each other.
    $front = Render-View $bmp $bones 'front' 8
    $side = Render-View $bmp $bones 'side' 8
    $pad = 24
    $prev = New-Object System.Drawing.Bitmap ($front.Width + $side.Width + $pad * 3), ([Math]::Max($front.Height, $side.Height) + $pad * 2)
    $g = [System.Drawing.Graphics]::FromImage($prev)
    $g.Clear([System.Drawing.Color]::FromArgb(255, 236, 242, 247))
    $g.DrawImage($front, $pad, $prev.Height - $pad - $front.Height)
    $g.DrawImage($side, $pad * 2 + $front.Width, $prev.Height - $pad - $side.Height)
    $g.Dispose()
    $prev.Save("$PreviewDir/$name.png", [System.Drawing.Imaging.ImageFormat]::Png)
    $front.Dispose(); $side.Dispose(); $prev.Dispose(); $bmp.Dispose()
    Write-Host ("  {0,-14} texture {1}x{2}, {3} cubes" -f $name, $W, $H, $allCubes.Count)
}

function Save-Art([string[]]$rows, [hashtable]$pal, [int]$scale, [string]$path) {
    $h = $rows.Count; $w = $rows[0].Length
    $bmp = New-Object System.Drawing.Bitmap ($w * $scale), ($h * $scale), ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    for ($y = 0; $y -lt $h; $y++) {
        if ($rows[$y].Length -ne $w) { throw "Art row $y of $path has length $($rows[$y].Length), expected $w" }
        for ($x = 0; $x -lt $w; $x++) {
            $ch = [string]$rows[$y][$x]
            $col = [System.Drawing.Color]::FromArgb(0, 0, 0, 0)
            if ($pal.ContainsKey($ch)) { $col = HexColor $pal[$ch] }
            for ($i = 0; $i -lt $scale; $i++) { for ($j = 0; $j -lt $scale; $j++) { $bmp.SetPixel($x * $scale + $i, $y * $scale + $j, $col) } }
        }
    }
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}

# ---------------------------------------------------------------- palette

$K = '#1b1b1b'
$gold = '#f2d22e'
$crown6 = @('X.XX.X', 'XXXXXX', 'XXXXXX')
$crown8 = @('X..XX..X', 'XX.XX.XX', 'XXXXXXXX', 'XXXXXXXX')
$shoe = '#7a4a22'
$cap = '#86bfe8'; $capD = '#5f9bd0'

# Police cap shared by Dog Man and Chief (child of the head bone).
function CapBone() {
    return Bone 'cap' 'head' @(0, 28, 0) @(
        (Cube @(-5, 28, -4.5) @(10, 4, 9) (F $cap) @{ north = (F $cap @((P 2 1 $gold $crown6))) }),
        (Cube @(-5, 28, -8.5) @(10, 1, 4) (F $capD))
    )
}

# Humanoid arms/legs shared by Dog Man and Chief.
function PoliceLimbs([string]$sleeve, [string]$hand, [string]$pants) {
    return @(
        (Bone 'rightArm' 'root' @(-5.5, 19, 0) @(
            (Cube @(-7, 12, -1.5) @(3, 7, 3) (F $sleeve)),
            (Cube @(-7, 9, -2.5) @(3, 3, 4) (F $hand)))),
        (Bone 'leftArm' 'root' @(5.5, 19, 0) @(
            (Cube @(4, 12, -1.5) @(3, 7, 3) (F $sleeve)),
            (Cube @(4, 9, -2.5) @(3, 3, 4) (F $hand)))),
        (Bone 'rightLeg' 'root' @(-2, 10, 0) @(
            (Cube @(-3.5, 2, -1.5) @(3, 8, 3) (F $pants)),
            (Cube @(-4, 0, -3) @(4, 2, 5) (F $shoe)))),
        (Bone 'leftLeg' 'root' @(2, 10, 0) @(
            (Cube @(0.5, 2, -1.5) @(3, 8, 3) (F $pants)),
            (Cube @(0, 0, -3) @(4, 2, 5) (F $shoe))))
    )
}

$models = [ordered]@{}

# ---------------------------------------------------------------- Dog Man (2 blocks tall, 1 wide)
$fur = '#d98b3a'; $furD = '#a8641f'; $furL = '#e6a45c'; $shirt = '#3d7fd6'; $pants = '#24379a'; $paw = '#c98a4e'
$models['dog_man'] = @(
    (Bone 'root' '' @(0, 0, 0)),
    (Bone 'body' 'root' @(0, 19, 0) @(
        (Cube @(-4, 10, -2) @(8, 9, 4) (F $shirt) @{ north = (F $shirt @((P 1 3 $gold $crown6), (Rx 3 0 2 1 '#2c5fae'))) }))),
    (Bone 'head' 'body' @(0, 19, 0) @(
        (Cube @(-4.5, 19, -4) @(9, 9, 8) (F $fur) @{ north = (F $fur @((Rx 2 2 1 2 $K), (Rx 6 2 1 2 $K))) }),
        (Cube @(-2.5, 19, -8) @(5, 4, 4) (F $furL) @{
            north = (F $furL @((Rx 1 0 3 1 $K), (Rx 0 3 5 1 '#5a5a5a')))
            east  = (F $furL @((Rx 1 1 1 1 $K), (Rx 2 2 1 1 $K)))
            west  = (F $furL @((Rx 2 1 1 1 $K), (Rx 1 2 1 1 $K)))
            up    = (F $furL @((Rx 1 2 1 1 $K), (Rx 3 1 1 1 $K), (Rx 1 0 3 1 $K)))
        }),
        (Cube @(-5.5, 21, -1) @(1, 6, 3) (F $furD)),
        (Cube @(4.5, 21, -1) @(1, 6, 3) (F $furD)))),
    (CapBone)
) + (PoliceLimbs $shirt $paw $pants)

# ---------------------------------------------------------------- Chief (2 blocks tall, 1 wide)
$skin = '#8a5a2b'; $shirtC = '#6fb0e0'; $pantsC = '#3f6fc0'; $mst = '#3e2410'
$models['chief'] = @(
    (Bone 'root' '' @(0, 0, 0)),
    (Bone 'body' 'root' @(0, 19, 0) @(
        (Cube @(-4, 10, -2) @(8, 9, 4) (F $shirtC) @{ north = (F $shirtC @((P 1 3 $gold $crown6))) }))),
    (Bone 'head' 'body' @(0, 19, 0) @(
        (Cube @(-4.5, 19, -4) @(9, 9, 8) (F $skin) @{
            north = (F $skin @((Rx 2 1 1 3 $K), (Rx 6 1 1 3 $K), (P 0 4 $mst @('X.X.X.X.X')), (Rx 1 5 7 1 $mst), (Rx 4 4 1 1 '#d6609a'), (Rx 3 7 3 1 '#2a1608')))
        }))),
    (CapBone)
) + (PoliceLimbs $shirtC $skin $pantsC)

# ---------------------------------------------------------------- Petey (2 blocks tall, 1.5 wide with tail)
$or = '#e0761f'; $orD = '#a9501a'; $mouth = '#4a2a10'
$stripes = @((Rx 0 2 8 1 $orD), (Rx 0 5 8 1 $orD), (Rx 0 8 8 1 $orD))
$whisk = F 'none' @((Rx 0 0 3 1 '#2a2a2a'), (Rx 0 2 3 1 '#2a2a2a')) $false
$models['petey'] = @(
    (Bone 'root' '' @(0, 0, 0)),
    (Bone 'body' 'root' @(0, 20, 0) @(
        (Cube @(-4, 10, -2) @(8, 10, 4) (F $or $stripes)))),
    (Bone 'head' 'body' @(0, 20, 0) @(
        (Cube @(-5, 20, -4) @(10, 10, 8) (F $or) @{
            north = (F $or @((Rx 2 2 1 3 $K), (Rx 7 2 1 3 $K), (Rx 4 5 2 1 $K), (Rx 3 7 4 1 $mouth), (Rx 1 6 1 1 $orD), (Rx 8 6 1 1 $orD), (Rx 8 7 1 1 $orD), (Rx 1 7 1 1 $orD)))
        }),
        (Cube @(-5, 30, -1) @(3, 2, 2) (F $or) @{ north = (F $or @((Rx 1 1 1 1 '#f0a0a0'))) }),
        (Cube @(2, 30, -1) @(3, 2, 2) (F $or) @{ north = (F $or @((Rx 1 1 1 1 '#f0a0a0'))) }),
        (Cube @(-8, 23, -3) @(3, 3, 0) $whisk),
        (Cube @(5, 23, -3) @(3, 3, 0) $whisk))),
    (Bone 'rightArm' 'root' @(-5.5, 20, 0) @(
        (Cube @(-7, 12, -1.5) @(3, 8, 3) (F $or @((Rx 0 2 3 1 $orD), (Rx 0 5 3 1 $orD)))),
        (Cube @(-7, 11, -2.5) @(3, 2, 3) (F $or)))),
    (Bone 'leftArm' 'root' @(5.5, 20, 0) @(
        (Cube @(4, 12, -1.5) @(3, 8, 3) (F $or @((Rx 0 2 3 1 $orD), (Rx 0 5 3 1 $orD)))),
        (Cube @(4, 11, -2.5) @(3, 2, 3) (F $or)))),
    (Bone 'rightLeg' 'root' @(-2, 10, 0) @(
        (Cube @(-3.5, 2, -1.5) @(3, 8, 3) (F $or @((Rx 0 2 3 1 $orD), (Rx 0 5 3 1 $orD)))),
        (Cube @(-4, 0, -3.5) @(4, 2, 5) (F $or)))),
    (Bone 'leftLeg' 'root' @(2, 10, 0) @(
        (Cube @(0.5, 2, -1.5) @(3, 8, 3) (F $or @((Rx 0 2 3 1 $orD), (Rx 0 5 3 1 $orD)))),
        (Cube @(0, 0, -3.5) @(4, 2, 5) (F $or)))),
    (Bone 'tail' 'body' @(-3, 12, 3) @(
        (Cube @(-10, 11, 2) @(8, 2, 2) (F $or @((Rx 2 0 1 2 $orD), (Rx 5 0 1 2 $orD)))),
        (Cube @(-10, 13, 2) @(2, 8, 2) (F $or @((Rx 0 2 2 1 $orD), (Rx 0 5 2 1 $orD))))))
)

# ---------------------------------------------------------------- Li'l Petey (1 block tall, 1 wide)
$lo = '#f0a040'; $loD = '#c07020'
$models['lil_petey'] = @(
    (Bone 'root' '' @(0, 0, 0)),
    (Bone 'body' 'root' @(0, 7, 0) @(
        (Cube @(-3, 3, -1.5) @(6, 4, 3) (F $lo @((Rx 0 1 6 1 $loD)))))),
    (Bone 'head' 'body' @(0, 7, 0) @(
        (Cube @(-4, 7, -3.5) @(8, 7, 7) (F $lo) @{
            north = (F $lo @((Rx 2 2 1 2 $K), (Rx 5 2 1 2 $K), (Rx 3 4 2 1 $K), (Rx 1 5 1 1 $loD), (Rx 6 5 1 1 $loD)))
        }),
        (Cube @(-4, 14, -1) @(2, 2, 2) (F $lo)),
        (Cube @(2, 14, -1) @(2, 2, 2) (F $lo)))),
    (Bone 'rightArm' 'root' @(-4, 7, 0) @((Cube @(-5, 3, -1) @(2, 4, 2) (F $lo)))),
    (Bone 'leftArm' 'root' @(4, 7, 0) @((Cube @(3, 3, -1) @(2, 4, 2) (F $lo)))),
    (Bone 'rightLeg' 'root' @(-1, 3, 0) @((Cube @(-2, 0, -1) @(2, 3, 2) (F $lo)))),
    (Bone 'leftLeg' 'root' @(1, 3, 0) @((Cube @(0, 0, -1) @(2, 3, 2) (F $lo)))),
    (Bone 'tail' 'body' @(0, 4, 1.5) @(
        (Cube @(-1, 3, 1.5) @(2, 2, 4) (F $lo @((Rx 0 1 2 1 $loD)))),
        (Cube @(-1, 5, 3.5) @(2, 5, 2) (F $lo @((Rx 0 2 2 1 $loD))))))
)

# ---------------------------------------------------------------- Sarah Hatoff (2 blocks tall, 1.5 wide with microphone)
$sk = '#d9a066'; $hair = '#7a4a20'; $dress = '#e8681c'; $btn = '#b0207a'; $shoeP = '#a02090'; $mic = '#2f5fae'; $grey = '#8a8a8a'; $lip = '#5a3010'
$models['sarah_hatoff'] = @(
    (Bone 'root' '' @(0, 0, 0)),
    (Bone 'body' 'root' @(0, 20, 0) @(
        (Cube @(-4, 12, -2) @(8, 8, 4) (F $dress) @{ north = (F $dress @((Rx 3 1 2 1 $btn), (Rx 3 3 2 1 $btn), (Rx 3 5 2 1 $btn))) }),
        (Cube @(-4.5, 9, -2.5) @(9, 3, 5) (F $dress)))),
    (Bone 'head' 'body' @(0, 20, 0) @(
        (Cube @(-4, 20, -4) @(8, 8, 8) (F $sk) @{
            north = (F $sk @((Rx 2 2 1 3 $K), (Rx 5 2 1 3 $K), (Rx 3 5 2 1 '#e88ab8'), (Rx 2 6 1 1 $lip), (Rx 3 7 2 1 $lip), (Rx 5 6 1 1 $lip)))
        }))),
    (Bone 'hair' 'head' @(0, 28, 0) @(
        (Cube @(-4.5, 28, -4.5) @(9, 1, 9) (F $hair)),
        (Cube @(-4.5, 20, 4) @(9, 8, 1) (F $hair)),
        (Cube @(-5, 21, -4.5) @(1, 7, 9) (F $hair)),
        (Cube @(4, 21, -4.5) @(1, 7, 9) (F $hair)),
        (Cube @(-7, 21, -1) @(2, 2, 3) (F $hair)),
        (Cube @(-8, 21, -1) @(1, 4, 3) (F $hair)),
        (Cube @(5, 21, -1) @(2, 2, 3) (F $hair)),
        (Cube @(7, 21, -1) @(1, 4, 3) (F $hair)),
        (Cube @(-4, 29, -1.5) @(3, 3, 3) (F $hair)),
        (Cube @(1, 29, -1.5) @(3, 3, 3) (F $hair)))),
    (Bone 'leftArm' 'root' @(5.5, 20, 0) @(
        (Cube @(4, 15, -1.5) @(3, 5, 3) (F $dress)),
        (Cube @(4, 12, -1.5) @(3, 3, 3) (F $sk)))),
    (Bone 'rightArm' 'root' @(-5.5, 20, 0) @(
        (Cube @(-7, 15, -1.5) @(3, 5, 3) (F $dress)),
        (Cube @(-7, 12, -1.5) @(3, 3, 3) (F $sk))) @(-70, 0, 0)),
    (Bone 'microphone' 'rightArm' @(-5.5, 13, 0) @(
        (Cube @(-6.5, 12, -5.5) @(2, 2, 4) (F $grey)),
        (Cube @(-7, 11.5, -8.5) @(3, 3, 3) (F $mic @((P 0 0 '#1c3d7a' @('.X.', 'X.X', '.X.'))) $false)))),
    (Bone 'rightLeg' 'root' @(-2, 9, 0) @(
        (Cube @(-3, 2, -1) @(2, 7, 2) (F $sk)),
        (Cube @(-3.5, 0, -2) @(3, 2, 3) (F $shoeP)))),
    (Bone 'leftLeg' 'root' @(2, 9, 0) @(
        (Cube @(1, 2, -1) @(2, 7, 2) (F $sk)),
        (Cube @(0.5, 0, -2) @(3, 2, 3) (F $shoeP))))
)

# ---------------------------------------------------------------- 80-HD (2 x 2 x 2 blocks, rideable robot)
$o8 = '#e39a35'; $o8D = '#a8641c'; $scr = '#b9dcf0'; $scrD = '#7fb2d4'
$seg4 = @((Rx 0 3 4 1 $o8D), (Rx 0 6 4 1 $o8D), (Rx 0 9 4 1 $o8D), (Rx 0 12 4 1 $o8D))
$models['eighty_hd'] = @(
    (Bone 'root' '' @(0, 0, 0)),
    (Bone 'body' 'root' @(0, 12, 0) @(
        (Cube @(-12, 12, -12) @(24, 18, 24) (F $o8 @((Rx 0 0 24 9 $scr), (Rx 0 9 24 1 $scrD))) @{ up = (F $scr); down = (F $o8) }))),
    (Bone 'rightArm' 'body' @(-14, 26, 0) @(
        (Cube @(-16, 12, -2) @(4, 14, 4) (F $o8 $seg4)),
        (Cube @(-17, 8, -3) @(5, 4, 6) (F $o8 @((Rx 2 0 1 4 $o8D)))))),
    (Bone 'leftArm' 'body' @(14, 26, 0) @(
        (Cube @(12, 12, -2) @(4, 14, 4) (F $o8 $seg4)),
        (Cube @(12, 8, -3) @(5, 4, 6) (F $o8 @((Rx 2 0 1 4 $o8D)))))),
    (Bone 'rightLeg' 'root' @(-8, 12, 0) @(
        (Cube @(-11, 3, -2.5) @(5, 9, 5) (F $o8 @((Rx 0 2 5 1 $o8D), (Rx 0 5 5 1 $o8D)))),
        (Cube @(-12, 0, -5.5) @(7, 3, 8) (F $o8 @((Rx 2 0 1 3 $o8D), (Rx 4 0 1 3 $o8D)))))),
    (Bone 'leftLeg' 'root' @(8, 12, 0) @(
        (Cube @(6, 3, -2.5) @(5, 9, 5) (F $o8 @((Rx 0 2 5 1 $o8D), (Rx 0 5 5 1 $o8D)))),
        (Cube @(5, 0, -5.5) @(7, 3, 8) (F $o8 @((Rx 2 0 1 3 $o8D), (Rx 4 0 1 3 $o8D))))))
)

# ---------------------------------------------------------------- Police car (3 long x 2 wide x 2 tall, front = north)
$cb = '#a9d4f0'; $cbD = '#6fa8d6'; $wh = '#f4f4f4'; $tire = '#24359a'; $hub = '#c8d0b0'; $bump = '#8a8a8a'; $red = '#d62a2a'
# Windows: clear glass (transparent pixels) inside a dark-blue frame, so you can see in and out.
$glassFrame = '#2f5f93'
$carSide = F $wh @((Rx 0 0 22 12 $glassFrame), (Rx 1 1 9 10 'none'), (Rx 11 1 10 10 'none'), (P 7 14 $gold $crown8))
$carEnd = F $wh @((Rx 0 0 28 12 $glassFrame), (Rx 1 1 26 10 'none'))
$wheel = F $tire
$wheelSide = F $tire @((Rx 3 3 2 2 $hub))
$models['police_car'] = @(
    (Bone 'root' '' @(0, 0, 0)),
    (Bone 'body' 'root' @(0, 0, 0) @(
        (Cube @(-14, 5, -22) @(28, 9, 12) (F $cb) @{ north = (F $cb @((Rx 2 2 4 2 '#fff2a0'), (Rx 22 2 4 2 '#fff2a0'))) }),
        (Cube @(-14, 5, 12) @(28, 8, 10) (F $cb) @{ south = (F $cb @((Rx 2 2 4 2 '#e03030'), (Rx 22 2 4 2 '#e03030'))) }),
        (Cube @(-14, 5, -10) @(28, 23, 22) $carEnd @{ east = $carSide; west = $carSide; up = (F $wh); down = (F $wh) }),
        (Cube @(-12, 3, -24) @(24, 4, 2) (F $bump)),
        (Cube @(-12, 3, 22) @(24, 4, 2) (F $bump)))),
    (Bone 'siren' 'body' @(0, 28, 0) @(
        (Cube @(-3, 28, -2) @(6, 3, 4) (F $red @((Rx 2 1 2 1 '#ffe0e0')))))),
    (Bone 'wheelFR' 'body' @(-14, 4, -16) @((Cube @(-16, 0, -20) @(4, 8, 8) $wheel @{ east = $wheelSide; west = $wheelSide }))),
    (Bone 'wheelFL' 'body' @(14, 4, -16) @((Cube @(12, 0, -20) @(4, 8, 8) $wheel @{ east = $wheelSide; west = $wheelSide }))),
    (Bone 'wheelBR' 'body' @(-14, 4, 16) @((Cube @(-16, 0, 12) @(4, 8, 8) $wheel @{ east = $wheelSide; west = $wheelSide }))),
    (Bone 'wheelBL' 'body' @(14, 4, 16) @((Cube @(12, 0, 12) @(4, 8, 8) $wheel @{ east = $wheelSide; west = $wheelSide })))
)

# ---------------------------------------------------------------- Molly (1 x 1 x 1 block, flying)
$g = '#5cbf3a'; $gD = '#3d8a26'; $lash = '#151515'; $lashOut = '#3a3a3a'
# Long eyelashes, like the drawing: three per eye rising from the top edge of each eye
# (x 1..5 and -5..-1), sticking out in front of the face. Inner lash is tallest, the middle
# one curls outward and the outer one steps out past the side of the head.
function MollyLashes([int]$side) {
    # $side = 1 for the eye at +x, -1 for the eye at -x; a cube [a, a+w] mirrors to [-(a+w), -a].
    $specs = @(
        @(1.5, 9, 1, 4, $lash),   # inner, tall
        @(3, 9, 1, 3, $lash),     # middle
        @(4, 12, 1, 1, $lash),    # middle tip, curling out
        @(5, 9, 1, 1, $lashOut),  # outer, stepping outward
        @(6, 10, 1, 1, $lashOut),
        @(7, 11, 1, 1, $lashOut)
    )
    foreach ($s in $specs) {
        $x = $s[0]; if ($side -lt 0) { $x = -($s[0] + $s[2]) }
        Cube @($x, $s[1], -6.5) @($s[2], $s[3], 1) (F $s[4])
    }
}
$models['molly'] = @(
    (Bone 'root' '' @(0, 0, 0)),
    (Bone 'head' 'root' @(0, 6, -2) (@(
        (Cube @(-6, 2, -6) @(12, 8, 8) (F $g) @{
            north = (F $g @((Rx 1 1 4 4 '#ffffff'), (Rx 7 1 4 4 '#ffffff'), (Rx 2 2 2 2 $K), (Rx 8 2 2 2 $K), (Rx 3 6 6 1 $K), (Rx 2 5 1 1 $K), (Rx 9 5 1 1 $K)))
        }),
        (Cube @(-2, 10, -5) @(4, 2, 5) (F $g))) + @(MollyLashes 1) + @(MollyLashes -1))),
    (Bone 'body' 'root' @(0, 4, 2) @(
        (Cube @(-4, 2, 2) @(8, 5, 6) (F $g)))),
    (Bone 'tail' 'body' @(0, 4, 8) @(
        (Cube @(-2, 2, 8) @(4, 3, 3) (F $g)),
        (Cube @(-2, 5, 9) @(4, 3, 2) (F $gD))))
)

Write-Host 'Generating models and textures:'
foreach ($name in $models.Keys) { Build-Model $name $models[$name] }

# ---------------------------------------------------------------- item + pack icons

$chips = @(
    '..DDDDDDDDDDDD..',
    '.DbbbbbbbbbbbbD.',
    '.DbbbbbbbbbbbbD.',
    '.DllllllllllllD.',
    '.DlwwwwwwwwwwlD.',
    '.DlwkkwkwkkwwlD.',
    '.DlwwwwwwwwwwlD.',
    '.DllllllllllllD.',
    '.DlllloooollllD.',
    '.DllloyyyyolllD.',
    '.DlloyyyyyyollD.',
    '.DllloyyyyolllD.',
    '.DlllloooollllD.',
    '.DbbbbbbbbbbbbD.',
    '.DbbbbbbbbbbbbD.',
    '..DDDDDDDDDDDD..'
)
Save-Art $chips @{ D = '#2a5aa8'; b = '#3f7fd8'; l = '#cfe9ff'; w = '#ffffff'; k = '#3a3a3a'; y = '#f5c431'; o = '#c98a12' } 1 "$RP/textures/items/dogman/chips.png"

$icon = @(
    '................',
    '...dddddddddd...',
    '..dccyccyccyccd.',
    '..dccyyyyyyyccd.',
    '.ddddddddddddddd',
    '..rffffffffff...',
    '..rffkfffkfff...',
    '..rffkfffkffff..',
    '..rfffffffffffk.',
    '..rfffffffggggg.',
    '..rrffffffffff..',
    '...rrffffffrr...',
    '...bbbbbbbbbb...',
    '..bbbbbyybbbbb..',
    '.bbbbbyyyybbbbb.',
    '.bbbbbbbbbbbbbb.'
)
$iconPal = @{ '.' = '#9fd8f5'; d = $capD; c = $cap; y = $gold; f = $fur; r = $furD; k = $K; g = '#5a5a5a'; b = $shirt }
Save-Art $icon $iconPal 8 "$RP/pack_icon.png"
Save-Art $icon $iconPal 8 "$BP/pack_icon.png"
Write-Host 'Done.'
