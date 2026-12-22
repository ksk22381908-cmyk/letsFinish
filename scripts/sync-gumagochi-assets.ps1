#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$SourceRoot = '',
    [switch]$Force,
    [switch]$EmbedGame
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell 5.1 (powershell.exe).'
}
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$projectRoot = Split-Path -Parent $PSScriptRoot
if (-not $SourceRoot) {
    $SourceRoot = Join-Path (Split-Path -Parent $projectRoot) 'GuMaGoChi'
}
$source = (Resolve-Path -LiteralPath $SourceRoot).Path
$exe = Join-Path $source 'GuMaGoChi.exe'
$enemyRoot = Join-Path $source 'assets/higgsfield/defense/enemies'
if (-not (Test-Path -LiteralPath $exe -PathType Leaf) -or
    -not (Test-Path -LiteralPath $enemyRoot -PathType Container)) {
    throw 'GuMaGoChi.exe and assets/higgsfield/defense/enemies must exist together. Use the original repository or an extracted release.'
}
$dest = Join-Path $projectRoot 'assets/gumagochi'
$sourceFull = [IO.Path]::GetFullPath($source).TrimEnd('\') + '\'
$destFull = [IO.Path]::GetFullPath($dest).TrimEnd('\') + '\'
if ($destFull.StartsWith($sourceFull, [StringComparison]::OrdinalIgnoreCase) -or
    $sourceFull.StartsWith($destFull, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Source and generated asset directories must be separate.'
}
# Use the same renderer and catalog used by GuMaGoChi itself, without launching the game.
[void][Reflection.Assembly]::LoadFrom($exe)
$format = [Drawing.Imaging.ImageFormat]::Png
$utf8 = New-Object Text.UTF8Encoding($false)
$scriptHash = (Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash
$manifestPath = Join-Path $dest 'manifest.json'
$old = @{}
if (Test-Path -LiteralPath $manifestPath) {
    $previous = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($entry in $previous.assets) { $old[$entry.key] = $entry }
}
$entries = New-Object 'System.Collections.Generic.List[object]'
$counts = @{generated=0; unchanged=0}
$actions = @('stand','walk','eat','throw','sleep','burrow')
# Stable per-enemy overrides. Unlisted/new enemies default to 64.
$enemySizes = @{'05'=128}
$sourceRevision = $null
if ((Test-Path -LiteralPath (Join-Path $source '.git')) -and (Get-Command git -ErrorAction SilentlyContinue)) {
    $revision = & git -C $source rev-parse HEAD 2>$null
    if ($LASTEXITCODE -eq 0) { $sourceRevision = [string]$revision }
}
$exeHash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash

function Get-BytesHash([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','') }
    finally { $sha.Dispose() }
}
function Get-PngBytes([Drawing.Image]$Image) {
    $stream = New-Object IO.MemoryStream
    try { $Image.Save($stream,$format); return ,$stream.ToArray() }
    finally { $stream.Dispose() }
}
function Write-AtomicBytes([string]$Path,[byte[]]$Bytes) {
    $folder = Split-Path -Parent $Path
    [void][IO.Directory]::CreateDirectory($folder)
    $tmp = Join-Path $folder ([IO.Path]::GetRandomFileName())
    try {
        [IO.File]::WriteAllBytes($tmp,$Bytes)
        if ([IO.File]::Exists($Path)) {
            $backup = $tmp + '.bak'
            [IO.File]::Replace($tmp,$Path,$backup)
            [IO.File]::Delete($backup)
        }
        else { [IO.File]::Move($tmp,$Path) }
    } finally {
        if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
    }
}
function New-Atlas([Drawing.Bitmap[]]$Frames,[int]$Cell,[int]$Columns,[Drawing.Rectangle]$Crop) {
    if ($Frames.Count -eq 0) { throw 'No source frames' }
    $rowCount = [int][Math]::Ceiling($Frames.Count / [double]$Columns)
    $atlas = New-Object Drawing.Bitmap(($Columns*$Cell),($rowCount*$Cell),[Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $graphics = [Drawing.Graphics]::FromImage($atlas)
    try {
        $graphics.Clear([Drawing.Color]::Transparent)
        $graphics.CompositingMode = [Drawing.Drawing2D.CompositingMode]::SourceCopy
        $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $scale = [Math]::Min($Cell / [double]$Crop.Width,$Cell / [double]$Crop.Height)
        $w = [Math]::Max(1,[int][Math]::Round($Crop.Width*$scale))
        $h = [Math]::Max(1,[int][Math]::Round($Crop.Height*$scale))
        for ($i=0; $i -lt $Frames.Count; $i++) {
            $x = ($i % $Columns)*$Cell + [int][Math]::Floor(($Cell-$w)/2)
            $y = [int][Math]::Floor($i/$Columns)*$Cell + $Cell-$h
            $box = New-Object Drawing.Rectangle($x,$y,$w,$h)
            $graphics.DrawImage($Frames[$i],$box,$Crop,[Drawing.GraphicsUnit]::Pixel)
        }
        return $atlas
    } catch { $atlas.Dispose(); throw }
    finally { $graphics.Dispose() }
}
# Compute one alpha bounding box for every frame in an enemy animation.
# One crop for the entire animation preserves alignment when it plays.
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
public static class GumaSyncBounds {
    public static Rectangle Union(Bitmap[] frames) {
        int l=Int32.MaxValue,t=Int32.MaxValue,r=-1,b=-1;
        foreach (var f in frames) {
            for (int y=0;y<f.Height;y++) for (int x=0;x<f.Width;x++)
                if (f.GetPixel(x,y).A>=16) {
                    l=Math.Min(l,x);t=Math.Min(t,y);r=Math.Max(r,x);b=Math.Max(b,y);
                }
        }
        if (r<l || b<t) throw new InvalidOperationException("Empty enemy animation");
        return Rectangle.FromLTRB(l,t,r+1,b+1);
    }
}
'@
function Publish-Animation([string]$Key,[string]$Name,[string]$Relative,[Drawing.Bitmap[]]$Frames,
    [int]$Cell,[int]$Columns,[Drawing.Rectangle]$Crop,[object]$Clips) {
    $output = Join-Path $dest $Relative
    # Hash the renderer's source frames before resizing. Source changes are detected
    # even if the filename or dimensions are unchanged. Include script/config changes.
    $hashes = foreach ($frame in $Frames) { Get-BytesHash (Get-PngBytes $frame) }
    $signatureFields = @($scriptHash, $Cell, $Columns, $Crop.ToString(), ($hashes -join ':'))
    $signature = Get-BytesHash ($utf8.GetBytes(($signatureFields -join '|')))
    $oldEntry = $old[$Key]
    $exists = Test-Path -LiteralPath $output -PathType Leaf
    if (-not $Force -and $oldEntry -and $exists -and
        $oldEntry.input_sha256 -eq $signature -and
        $oldEntry.output_sha256 -eq (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash) {
        $outputHash = $oldEntry.output_sha256
        $counts.unchanged++
    } else {
        $atlas = New-Atlas $Frames $Cell $Columns $Crop
        try { $bytes = Get-PngBytes $atlas; Write-AtomicBytes $output $bytes; $outputHash = Get-BytesHash $bytes }
        finally { $atlas.Dispose() }
        $counts.generated++
        Write-Host "Generated $Relative"
    }
    $entries.Add([ordered]@{
        key=$Key; name=$Name; path=$Relative; cell=$Cell; columns=$Columns
        rows=[int][Math]::Ceiling($Frames.Count/[double]$Columns)
        frame_count=$Frames.Count; anchor='bottom-center'; clips=$Clips
        input_sha256=$signature; output_sha256=$outputHash
    })
}
function Export-Character([string]$Key,[string]$Name,[int]$Species,[int]$Evolution=-1) {
    $frames = New-Object 'System.Collections.Generic.List[System.Drawing.Bitmap]'
    $clips = [ordered]@{}
    $size = 128
    try {
        for ($row=0;$row -lt $actions.Count;$row++) {
            $action = $actions[$row]
            $fps = if ($action -eq 'sleep' -or ($action -eq 'stand' -and $Species -lt 0)) {2} else {4}
            $clips[$action] = [ordered]@{start=$row*4; count=4; fps=$fps; loop=($action -in @('stand','walk','sleep'))}
            for ($i=0;$i -lt 4;$i++) {
                $image = New-Object Drawing.Bitmap($size,$size,[Drawing.Imaging.PixelFormat]::Format32bppArgb)
                $frames.Add($image)
                $g = [Drawing.Graphics]::FromImage($image)
                try {
                    $g.Clear([Drawing.Color]::Transparent)
                    $box = New-Object Drawing.Rectangle(0,0,$size,$size)
                    if (-not [GuMaGoChi.Sprites]::Draw($g,$box,$action,($i/[double]$fps),$false,$Species,$Evolution)) {
                        throw "Missing character animation: $Key/$action/$i"
                    }
                } finally { $g.Dispose() }
            }
        }
        Publish-Animation "character/$Key" $Name "characters/$Key.png" ($frames.ToArray()) 64 4 (New-Object Drawing.Rectangle(0,0,$size,$size)) $clips
    } finally { foreach ($frame in $frames) { $frame.Dispose() } }
}
try {
    Export-Character 'baby' 'baby' -1
    foreach ($species in [GuMaGoChi.Catalog]::Current) {
        Export-Character ('species-{0:00}' -f $species.Id) $species.Name $species.Id
    }
    foreach ($evolution in [GuMaGoChi.Evolutions]::All) {
        Export-Character ('evolution-{0:00}' -f $evolution.Id) $evolution.Name $evolution.Parent $evolution.Id
    }
    $dirs = @(Get-ChildItem -LiteralPath $enemyRoot -Directory | Where-Object Name -Match '^\d+$' | Sort-Object Name)
    if ($dirs.Count -eq 0) { throw 'No numeric enemy folders found.' }
    foreach ($dir in $dirs) {
        $files = @(Get-ChildItem -LiteralPath $dir.FullName -File -Filter '*.png' | Where-Object BaseName -Match '^\d+$' | Sort-Object {[int]$_.BaseName})
        if ($files.Count -eq 0) { throw "No frames in $($dir.FullName)" }
        $frames = New-Object 'System.Collections.Generic.List[System.Drawing.Bitmap]'
        try {
            for ($i=0;$i -lt $files.Count;$i++) {
                if ([int]$files[$i].BaseName -ne $i) { throw "Noncontiguous enemy frames: $($dir.Name)" }
                $image = [Drawing.Bitmap]::FromFile($files[$i].FullName)
                $frames.Add($image)
                if ($image.Width -ne $frames[0].Width -or $image.Height -ne $frames[0].Height) { throw "Mixed enemy frame sizes: $($dir.Name)" }
            }
            $crop = [GumaSyncBounds]::Union($frames.ToArray())
            $size = if ($enemySizes.ContainsKey($dir.Name)) {$enemySizes[$dir.Name]} else {64}
            $clip = [ordered]@{walk=[ordered]@{start=0;count=$frames.Count;fps=8;loop=$true}}
            Publish-Animation "enemy/$($dir.Name)" $dir.Name "enemies/$($dir.Name).png" ($frames.ToArray()) $size 4 $crop $clip
        } finally { foreach ($frame in $frames) {$frame.Dispose()} }
    }
    $manifest = [ordered]@{schema=1; source_repository='GuMaGoChi'; source_commit=$sourceRevision; source_exe_sha256=$exeHash; assets=$entries.ToArray()}
    $json = $manifest | ConvertTo-Json -Depth 12
    if (-not (Test-Path -LiteralPath $manifestPath) -or (Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8) -cne $json) {
        Write-AtomicBytes $manifestPath ($utf8.GetBytes($json))
    }
    $active = @{}; foreach ($entry in $entries) {$active[$entry.key]=$true}
    foreach ($key in $old.Keys) {
        if (-not $active.ContainsKey($key)) { Write-Warning "Inactive asset retained on disk (excluded from manifest): $key" }
    }
    Write-Host "Done. Generated=$($counts.generated) Unchanged=$($counts.unchanged) Active=$($entries.Count)"
    Write-Host $manifestPath
    if ($EmbedGame) {
        $page = Join-Path $projectRoot 'index.html'
        $html = [IO.File]::ReadAllText($page)
        $marker = [regex]'(?m)^const GUMA = \[.*\];(?=\r?$)'
        if ($marker.Matches($html).Count -ne 1) { throw 'Missing or duplicate GUMA marker.' }
        $images = foreach ($name in ('enemies/00','enemies/01','enemies/02','enemies/03','enemies/04','enemies/05','characters/baby')) {
            $file = Join-Path $dest ($name + '.png')
            'data:image/png;base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes($file))
        }
        $line = 'const GUMA = ' + (ConvertTo-Json -InputObject $images -Compress) + ';'
        $updated = $marker.Replace($html, $line)
        if ($updated -cne $html) { Write-AtomicBytes $page ($utf8.GetBytes($updated)) }
        Write-Host 'Game ready: 7 embedded sheets.'
    }
} finally { [GuMaGoChi.Sprites]::Dispose() }
