#requires -Version 5.1
param([string]$SourceRoot)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$work = Join-Path ([IO.Path]::GetTempPath()) ('guma-test-' + [guid]::NewGuid().ToString('N'))
$bin = Join-Path $work 'scripts'
[void][IO.Directory]::CreateDirectory($bin)
$tool = Join-Path $bin 'sync-gumagochi-assets.ps1'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'sync-gumagochi-assets.ps1') -Destination $tool
$fixture = -not $SourceRoot
if ($fixture) {
    $SourceRoot = Join-Path $work 'fixture'
    [void][IO.Directory]::CreateDirectory($SourceRoot)
    Add-Type -ReferencedAssemblies System.Drawing -OutputAssembly (Join-Path $SourceRoot 'GuMaGoChi.exe') -OutputType Library -TypeDefinition @'
using System.Drawing;
namespace GuMaGoChi {
    public class Species { public int Id=1, Parent=1; public string Name="test"; }
    public static class Catalog { public static Species[] Current={new Species()}; }
    public static class Evolutions { public static Species[] All={new Species()}; }
    public static class Sprites {
        public static bool Draw(Graphics g, Rectangle r, string name, double t, bool flip, int species, int evolution) {
            g.FillEllipse(Brushes.Green, 20+(int)(t*10), 50, 40, 70);
            return true;
        }
        public static void Dispose() {}
    }
}
'@
    foreach ($id in '00','05') {
        $folder = Join-Path $SourceRoot "assets/higgsfield/defense/enemies/$id"
        [void][IO.Directory]::CreateDirectory($folder)
        $im = New-Object Drawing.Bitmap(64,64)
        $g = [Drawing.Graphics]::FromImage($im)
        foreach ($i in 0..7) {
            $g.Clear([Drawing.Color]::Transparent)
            $g.FillRectangle([Drawing.Brushes]::Blue,10+$i,10,24,40)
            $im.Save((Join-Path $folder ('{0:00}.png' -f $i)),[Drawing.Imaging.ImageFormat]::Png)
        }
        $g.Dispose()
        $im.Dispose()
    }
}
# Verify the downloaded desktop renderer before offering to unblock this EXE.
# GuMaGoChi commit ee16bde94b2e59de60174fcea65db7e0a115b003
if (-not $fixture) {
    $renderer = Join-Path $SourceRoot 'GuMaGoChi.exe'
    $expected = '75185FF8CB3ECCA02D81C16B6322D173F21411E0931E9816D0EA6658B876C048'
    $actual = (Get-FileHash -LiteralPath $renderer -Algorithm SHA256).Hash
    $zone = Get-Item -LiteralPath $renderer -Stream Zone.Identifier -ErrorAction SilentlyContinue
    Write-Host "Renderer SHA256: $actual"
    Write-Host "Download marker: $([bool]$zone)"
    if ($zone) {
        if ($actual -ne $expected) {
            throw 'Downloaded EXE differs from the checked GitHub version. No files were unblocked. Verify the source version before continuing.'
        }
        Add-Type -AssemblyName System.Windows.Forms
        $prompt = "Verified against GitHub GuMaGoChi ee16bde." + [Environment]::NewLine +
                  $renderer + [Environment]::NewLine + [Environment]::NewLine +
                  "Remove the Windows download block from this EXE only and run the asset test?"
        $answer = [System.Windows.Forms.MessageBox]::Show($prompt,'GuMaGoChi - Verified EXE','YesNo','Question','Button2')
        if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) {
            throw 'Cancelled. The EXE is still blocked.'
        }
        if ((Get-FileHash -LiteralPath $renderer -Algorithm SHA256).Hash -ne $expected) {
            throw 'The EXE changed during verification. Stopping.'
        }
        Unblock-File -LiteralPath $renderer -ErrorAction Stop
        if (Get-Item -LiteralPath $renderer -Stream Zone.Identifier -ErrorAction SilentlyContinue) {
            throw 'Download marker still present. Check file permissions.'
        }
        Write-Host 'Unblocked the verified renderer only.'
    }
}
function Invoke-Conversion {
    $savedPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $log = & powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $tool -SourceRoot $SourceRoot 2>&1
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $savedPreference }
    $log | ForEach-Object { Write-Host $_ }
    if ($code -ne 0) { throw "Conversion failed (exit $code). See the error above." }
    return ($log -join ' ')
}
Write-Host "Scratch output: $work"
$first = Invoke-Conversion
$assets = Join-Path $work 'assets/gumagochi'
$path = Join-Path $assets 'manifest.json'
$list = (Get-Content -Raw -LiteralPath $path -Encoding UTF8 | ConvertFrom-Json).assets
if ($list.Count -lt 3 -or ($fixture -and $list.Count -ne 5)) { throw 'Wrong asset count' }
foreach ($item in $list) {
    $file = Join-Path $assets $item.path
    if ((Get-FileHash -LiteralPath $file).Hash -ne $item.output_sha256) { throw "Hash mismatch $file" }
    $img = [Drawing.Bitmap]::FromFile($file)
    try {
        $cell = if ($item.key -eq 'enemy/05') {128} else {64}
        if ($item.cell -ne $cell -or $img.Width -ne 4*$cell -or $img.Height -ne $item.rows*$cell) { throw "Invalid sheet $file" }
        if ($item.key -like 'character/*' -and $item.frame_count -ne 24) { throw "Invalid character $file" }
        for ($i=0;$i -lt $item.frame_count;$i++) {
            $visible=$false
            for ($y=0;$y -lt $cell -and !$visible;$y+=2) {
                for ($x=0;$x -lt $cell;$x+=2) {
                    if ($img.GetPixel(($i%4)*$cell+$x,[int][Math]::Floor($i/4)*$cell+$y).A -gt 16) { $visible=$true; break }
                }
            }
            if (!$visible) { throw "Blank frame $file $i" }
        }
    } finally { $img.Dispose() }
}
$second = Invoke-Conversion
if ($second -notmatch "Generated=0 Unchanged=$($list.Count) ") { throw 'Incremental conversion failed' }
if ($fixture) {
    [IO.File]::WriteAllText((Join-Path $assets 'characters/baby.png'),'broken')
    if ((Invoke-Conversion) -notmatch 'Generated=1 Unchanged=4 ') { throw 'Repair failed' }
}
Write-Host "PASS: $($list.Count) sheets. Synthetic input: $fixture"
