<#
  Privacy-bewaker: blokkeert een commit als er persoonlijke data in zit.
  Wordt automatisch gedraaid door de git pre-commit hook (scripts/hooks/pre-commit).
  Faalt "dicht": ontbreekt de termenlijst, dan wordt de commit ook geblokkeerd.
#>
$ErrorActionPreference = 'Stop'
$git = 'C:\Program Files\Git\cmd\git.exe'
if (-not (Test-Path $git)) { $git = 'git' }
$root = (& $git rev-parse --show-toplevel).Trim()
$termsPath = Join-Path $root 'scripts\personal_terms_private.txt'
if (-not (Test-Path $termsPath)) { Write-Host 'PRIVACY-BEWAKER: termenlijst ontbreekt; commit geblokkeerd.' -ForegroundColor Red; exit 1 }

$terms = Get-Content $termsPath -Encoding UTF8 | Where-Object { $_ -and -not $_.StartsWith('#') }
# Extra vaste regels: e-mailadressen, geheime sleutels, data-exports
$extra = @(
  '[\w.+-]+@(?!users\.noreply\.github\.com)[\w-]+\.[\w.]+',   # e-mailadres
  'sb_secret_[A-Za-z0-9_-]{8,}', 'eyJhbGciOi[A-Za-z0-9_-]{10,}', # geheime sleutels / tokens
  '"\d{1,2} [A-Z][a-z]{2} 20\d\d, \d\d:\d\d"',                # Hevy-dataregel
  '^\d+,20\d\d\.\d\d\.\d\d,\d\d:\d\d'                         # Renpho-dataregel
)
$rx = [regex]::new('(' + (($terms + $extra) -join ')|(') + ')', 'IgnoreCase, Multiline')

$files = & $git diff --cached --name-only --diff-filter=ACMR
$bad = @()
foreach ($f in $files) {
  if ($f -match '(^|/)legacy/|_private|CLAUDE\.md|\.csv$|recovery') { $bad += "$f  (bestand hoort nooit online)"; continue }
  if ($f -eq 'scripts/privacy-guard.ps1') { continue }
  $content = (& $git show ":$f") -join "`n"
  $m = $rx.Matches($content)
  if ($m.Count) { $bad += "$f  ($($m.Count)x, bv. '$($m[0].Value)')" }
}
if ($bad.Count) {
  Write-Host 'PRIVACY-BEWAKER: commit geblokkeerd, persoonlijke data gevonden in:' -ForegroundColor Red
  $bad | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }
  exit 1
}
Write-Host "Privacy-bewaker: $(@($files).Count) bestand(en) gecontroleerd, niets persoonlijks gevonden." -ForegroundColor Green
exit 0
