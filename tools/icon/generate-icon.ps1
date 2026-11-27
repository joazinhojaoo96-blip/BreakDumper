param(
    [string]$Output = (Join-Path $PSScriptRoot "..\..\BreakDumper\Assets.xcassets\AppIcon.appiconset\AppIcon.png")
)

# Reproducible 1024x1024 app icon. Pure local rendering, no network.
Add-Type -AssemblyName System.Drawing

$size = 1024
$bmp = [System.Drawing.Bitmap]::new($size, $size)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

$full = [System.Drawing.Rectangle]::new(0, 0, $size, $size)
$bg = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
    $full,
    [System.Drawing.Color]::FromArgb(5, 9, 20),
    [System.Drawing.Color]::FromArgb(11, 41, 62),
    55)
$g.FillRectangle($bg, $full)

$gridPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(20, 80, 110), 1)
for ($i = 0; $i -le $size; $i += 64) {
    $g.DrawLine($gridPen, $i, 0, $i, $size)
    $g.DrawLine($gridPen, 0, $i, $size, $i)
}

function New-RoundedRect([int]$x, [int]$y, [int]$w, [int]$h, [int]$r) {
    $path = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $d = $r * 2
    [void]$path.AddArc($x, $y, $d, $d, 180, 90)
    [void]$path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    [void]$path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    [void]$path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

$x = 184; $y = 244; $w = 656; $h = 536; $r = 40
$win = New-RoundedRect $x $y $w $h $r

$body = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(9, 22, 36))
$g.FillPath($body, $win)

foreach ($lw in @(28, 18, 10, 5)) {
    $a = switch ($lw) { 28 { 10 } 18 { 22 } 10 { 55 } default { 235 } }
    $pen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb($a, 45, 232, 224), $lw)
    $g.DrawPath($pen, $win)
}

$barPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(90, 45, 232, 224), 3)
$g.DrawLine($barPen, $x + 4, $y + 78, $x + $w - 4, $y + 78)

$dotColors = @(
    [System.Drawing.Color]::FromArgb(255, 45, 232, 224),
    [System.Drawing.Color]::FromArgb(190, 45, 232, 224),
    [System.Drawing.Color]::FromArgb(130, 45, 232, 224)
)
for ($i = 0; $i -lt 3; $i++) {
    $dx = $x + 44 + $i * 34
    $b = [System.Drawing.SolidBrush]::new($dotColors[$i])
    $g.FillEllipse($b, $dx, $y + 33, 20, 20)
}

$barBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(120, 45, 232, 224))
$g.FillRectangle($barBrush, $x + 46, $y + 118, 190, 9)
$g.FillRectangle($barBrush, $x + 46, $y + 146, 120, 9)
$g.FillRectangle($barBrush, $x + 46, $y + 174, 240, 9)

$font = [System.Drawing.Font]::new("Consolas", 210, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
$sf = [System.Drawing.StringFormat]::new()
$sf.Alignment = [System.Drawing.StringAlignment]::Center
$sf.LineAlignment = [System.Drawing.StringAlignment]::Center

$box = [System.Drawing.RectangleF]::new($x, $y + 150, $w, $h - 230)
foreach ($o in @(6, 3)) {
    $glow = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(45, 45, 232, 224))
    $shifted = [System.Drawing.RectangleF]::new($box.X + $o, $box.Y, $box.Width, $box.Height)
    $g.DrawString("{ }", $font, $glow, $shifted, $sf)
}
$main = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 120, 255, 246))
$g.DrawString("{ }", $font, $main, $box, $sf)

$accent = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(200, 45, 232, 224))
$g.FillRectangle($accent, $x + 120, $y + $h - 54, $w - 240, 5)

$dir = [System.IO.Path]::GetDirectoryName($Output)
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$bmp.Save($Output, [System.Drawing.Imaging.ImageFormat]::Png)

$g.Dispose()
$bmp.Dispose()
"ICON: $Output"
