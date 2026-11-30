# Maakt de app-iconen in de huisstijl: inkt-vlak met een brons-gouden halter.
param([string] $Out = (Join-Path (Split-Path $PSScriptRoot -Parent) 'icons'))
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force $Out | Out-Null

function Add-RoundRect($path, [float]$x, [float]$y, [float]$w, [float]$h, [float]$r) {
  $d = 2 * $r
  $path.AddArc($x, $y, $d, $d, 180, 90)
  $path.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $path.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
  $path.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $path.CloseFigure()
}

foreach ($size in 180, 192, 512) {
  $s = [float]$size
  $bmp = New-Object System.Drawing.Bitmap $size, $size
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.PixelOffsetMode = 'HighQuality'
  $g.Clear([System.Drawing.Color]::FromArgb(20, 22, 24))          # inkt #141618
  $gold = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(181, 142, 52))   # brons-goud #B58E34
  $p = New-Object System.Drawing.Drawing2D.GraphicsPath
  # stang
  Add-RoundRect $p (0.30*$s) (0.475*$s) (0.40*$s) (0.05*$s) (0.025*$s)
  # binnenste schijven
  Add-RoundRect $p (0.25*$s) (0.33*$s) (0.075*$s) (0.34*$s) (0.03*$s)
  Add-RoundRect $p (0.675*$s) (0.33*$s) (0.075*$s) (0.34*$s) (0.03*$s)
  # buitenste schijven
  Add-RoundRect $p (0.185*$s) (0.39*$s) (0.055*$s) (0.22*$s) (0.025*$s)
  Add-RoundRect $p (0.76*$s) (0.39*$s) (0.055*$s) (0.22*$s) (0.025*$s)
  $g.FillPath($gold, $p)
  $bmp.Save((Join-Path $Out "icon-$size.png"), [System.Drawing.Imaging.ImageFormat]::Png)
  $p.Dispose(); $gold.Dispose(); $g.Dispose(); $bmp.Dispose()
}
"Iconen gemaakt in $Out"
