# Maakt de app-iconen (antraciet vlak, blauwe accentbalk, witte "FC").
param([string] $Out = (Join-Path (Split-Path $PSScriptRoot -Parent) 'icons'))
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force $Out | Out-Null
foreach ($size in 180, 192, 512) {
  $bmp = New-Object System.Drawing.Bitmap $size, $size
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
  $g.Clear([System.Drawing.Color]::FromArgb(42, 45, 50))
  $blue = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(61, 139, 255))
  $g.FillRectangle($blue, [int]($size * 0.2), [int]($size * 0.70), [int]($size * 0.6), [int]($size * 0.07))
  $fontName = if ((New-Object System.Drawing.Text.InstalledFontCollection).Families.Name -contains 'Bahnschrift') { 'Bahnschrift' } else { 'Segoe UI' }
  $font = New-Object System.Drawing.Font $fontName, ([float]($size * 0.34)), ([System.Drawing.FontStyle]::Bold), ([System.Drawing.GraphicsUnit]::Pixel)
  $fmt = New-Object System.Drawing.StringFormat; $fmt.Alignment = 'Center'; $fmt.LineAlignment = 'Center'
  $rect = New-Object System.Drawing.RectangleF 0, ([float]($size * -0.04)), $size, $size
  $g.DrawString('FC', $font, [System.Drawing.Brushes]::White, $rect, $fmt)
  $bmp.Save((Join-Path $Out "icon-$size.png"), [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
}
"Iconen gemaakt in $Out"
