# Draws FrontTube's own artwork next to this script: icon.png, splash.png, logo.png, tile@1080.png, tile@720.png.
# Everything is drawn here from shapes and Roboto (fonts/, Apache-2.0); no picture is read. The mark: a red card with a
# play triangle and its long shadow, in front of a darker card. The PNGs are kept in the repo, so building needs no Windows.
Add-Type -AssemblyName System.Drawing
$fonts = New-Object Drawing.Text.PrivateFontCollection
$fonts.AddFontFile((Resolve-Path "$PSScriptRoot\..\fonts\Roboto-Regular.ttf").Path)
$fonts.AddFontFile((Resolve-Path "$PSScriptRoot\..\fonts\Roboto-Bold.ttf").Path)
$roboto = $fonts.Families[0]
function Rgb($r, $g, $b, $a = 255) { New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb($a, $r, $g, $b)) }

function New-Canvas([int]$w, [int]$h) {
    $b = New-Object Drawing.Bitmap $w, $h, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($b)
    $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'; $g.InterpolationMode = 'HighQualityBicubic'
    $b, $g
}

function New-Round([float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath; $d = 2 * $r
    $p.AddArc($x, $y, $d, $d, 180, 90); $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90); $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90); $p.CloseFigure()
    , $p
}

# The mark, $h high and 1.3 $h wide. $mono: white with the triangle cut out, for the page's faint logo.
function Draw-Mark($g, [float]$x, [float]$y, [float]$h, [switch]$mono) {
    $cw = 1.14 * $h; $ch = 0.84 * $h; $o = 0.16 * $h; $r = 0.17 * $h
    $back = New-Round ($x + $o) $y $cw $ch $r
    $front = New-Round $x ($y + $o) $cw $ch $r
    $cx = $x + $cw / 2; $cy = $y + $o + $ch / 2; $t = 0.21 * $h
    $a = New-Object Drawing.PointF ($cx - 0.72 * $t), ($cy - $t)
    $b = New-Object Drawing.PointF ($cx + 1.08 * $t), $cy
    $c = New-Object Drawing.PointF ($cx - 0.72 * $t), ($cy + $t)
    $tri = New-Object Drawing.Drawing2D.GraphicsPath; $tri.AddPolygon([Drawing.PointF[]]@($a, $b, $c))
    if ($mono) {
        $gap = 0.05 * $h
        $s = $g.Save(); $g.SetClip((New-Round ($x - $gap) ($y + $o - $gap) ($cw + 2 * $gap) ($ch + 2 * $gap) ($r + $gap)), 'Exclude')
        $g.FillPath((Rgb 255 255 255 150), $back); $g.Restore($s)
        $whole = New-Object Drawing.Drawing2D.GraphicsPath; $whole.FillMode = 'Alternate'
        $whole.AddPath($front, $false); $whole.AddPath($tri, $false)
        $g.FillPath((Rgb 255 255 255), $whole)
        return
    }
    $g.FillPath((Rgb 142 20 24), $back)
    # A soft shadow of the front card on the back one.
    $s = $g.Save(); $g.SetClip($back)
    foreach ($i in 1..6) { $k = 0.012 * $h * $i; $g.FillPath((Rgb 0 0 0 14), (New-Round ($x - $k) ($y + $o - $k) ($cw + 2 * $k) ($ch + 2 * $k) ($r + $k))) }
    $g.Restore($s)
    $g.FillPath((Rgb 235 50 47), $front)
    $s = $g.Save(); $g.SetClip($front)
    $l = 2 * $h
    $g.FillPolygon((Rgb 176 28 30), [Drawing.PointF[]]@($b, (New-Object Drawing.PointF ($b.X + $l), ($b.Y + $l)), (New-Object Drawing.PointF ($c.X + $l), ($c.Y + $l)), $c))
    $g.Restore($s)
    $pen = New-Object Drawing.Pen ([Drawing.Color]::White), ([float](0.05 * $h)); $pen.LineJoin = 'Round'
    $g.FillPath((Rgb 255 255 255), $tri); $g.DrawPath($pen, $tri)
}

# "Front" light, "Tube" bold; returns the right edge. $mid: the middle of the capitals.
function Draw-Name($g, [float]$x, [float]$mid, [float]$size, $brush) {
    $fmt = [Drawing.StringFormat]::GenericTypographic
    $right = $x; $dy = $null
    foreach ($part in @(@('Front', 'Regular'), @('Tube', 'Bold'))) {
        $p = New-Object Drawing.Drawing2D.GraphicsPath
        $p.AddString($part[0], $roboto, [int][Drawing.FontStyle]($part[1]), $size, (New-Object Drawing.PointF 0, 0), $fmt)
        $b = $p.GetBounds()
        $m = New-Object Drawing.Drawing2D.Matrix; if ($null -eq $dy) { $dy = $mid - $b.Y - $b.Height / 2 }; $m.Translate($right - $b.X, $dy); $p.Transform($m)
        if ($brush) { $g.FillPath($brush, $p) }
        $right += $b.Width + 0.035 * $size
    }
    $right - 0.035 * $size
}

# Mark and name side by side, centred in the box.
function Draw-Logo($g, [float]$w, [float]$h, [float]$mark, [float]$size, $brush, [switch]$mono) {
    $gap = 0.24 * $mark
    $name = Draw-Name $g 0 0 $size $null
    $x = ($w - 1.3 * $mark - $gap - $name) / 2
    Draw-Mark $g $x (($h - $mark) / 2) $mark -mono:$mono
    [void](Draw-Name $g ($x + 1.3 * $mark + $gap) ($h / 2 + 0.08 * $mark) $size $brush)
}

$png = [Drawing.Imaging.ImageFormat]::Png
$b, $g = New-Canvas 400 400
$g.FillRectangle((Rgb 33 33 33), 0, 0, 400, 400)
Draw-Mark $g 63 95 210; $g.Dispose(); $b.Save("$PSScriptRoot\icon.png", $png)

$b, $g = New-Canvas 1984 444
Draw-Logo $g 1984 444 290 268 (Rgb 255 255 255); $g.Dispose(); $b.Save("$PSScriptRoot\splash.png", $png)

$b, $g = New-Canvas 480 96
Draw-Logo $g 480 96 80 74 (Rgb 255 255 255) -mono; $g.Dispose(); $b.Save("$PSScriptRoot\logo.png", $png)

# The home screen tile: the stock tiles' sizes and corner radius (14 at 1080), measured on the Settings tile.
foreach ($s in @(@(282, 159, 1080), @(188, 106, 720))) {
    $w = $s[0]; $h = $s[1]; $k = $w / 282
    $pic, $g = New-Canvas $w $h
    $g.FillRectangle((New-Object Drawing.Drawing2D.LinearGradientBrush (New-Object Drawing.Point 0, -1), (New-Object Drawing.Point 0, ($h + 1)),
        ([Drawing.Color]::FromArgb(255, 56, 56, 56)), ([Drawing.Color]::FromArgb(255, 28, 28, 28))), 0, 0, $w, $h)
    Draw-Logo $g $w $h (46 * $k) (35 * $k) (Rgb 255 255 255); $g.Dispose()
    $b, $g = New-Canvas $w $h
    $g.FillPath((New-Object Drawing.TextureBrush $pic), (New-Round 0 0 $w $h (14 * $k))); $g.Dispose()
    $b.Save("$PSScriptRoot\tile@$($s[2]).png", $png)
}
Get-ChildItem $PSScriptRoot -Filter *.png | Select-Object Name, Length
