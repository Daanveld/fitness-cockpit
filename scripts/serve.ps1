# Kleine lokale webserver om de app op de laptop te testen: http://localhost:8080
# Serveert alleen wat ook online staat (geen legacy/, geen *_private-bestanden).
# -Tests: ook tests\ (incl. prive testdata) serveren, alleen lokaal.
param([int] $Port = 8080, [string] $Root = (Split-Path $PSScriptRoot -Parent), [switch] $Tests)
$mime = @{ '.html'='text/html; charset=utf-8'; '.js'='text/javascript; charset=utf-8'; '.css'='text/css';
           '.json'='application/json'; '.webmanifest'='application/manifest+json'; '.png'='image/png'; '.svg'='image/svg+xml' }
$l = New-Object System.Net.HttpListener
$l.Prefixes.Add("http://localhost:$Port/")
$l.Start()
"Server draait op http://localhost:$Port/  (stoppen: Ctrl+C)"
try {
  while ($l.IsListening) {
    $ctx = $l.GetContext()
    $rel = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath.TrimStart('/'))
    if ($rel -eq '') { $rel = 'index.html' }
    $path = [IO.Path]::GetFullPath((Join-Path $Root $rel))
    $blocked = -not $path.StartsWith($Root) -or $rel -match '(^|/)(legacy|\.git|supabase|scripts)(/|$)|_private|CLAUDE\.md'
    if ($Tests -and $rel -match '^tests/' -and $path.StartsWith($Root)) { $blocked = $false }
    if (-not $Tests -and $rel -match '^tests/') { $blocked = $true }
    if (-not $blocked -and (Test-Path $path -PathType Leaf)) {
      $bytes = [IO.File]::ReadAllBytes($path)
      $ext = [IO.Path]::GetExtension($path).ToLower()
      $ctx.Response.ContentType = if ($mime[$ext]) { $mime[$ext] } else { 'application/octet-stream' }
      $ctx.Response.Headers.Add('Cache-Control', 'no-cache')
      $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    } else { $ctx.Response.StatusCode = 404 }
    $ctx.Response.Close()
  }
} finally { $l.Stop() }
