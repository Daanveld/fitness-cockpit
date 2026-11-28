# Maakt tests\fixture_private.json: de rijen zoals Supabase ze teruggeeft (uit de
# import-SQL) plus de originele ingebakken CSV's uit de oude app. PRIVE.
param([string] $Root = (Split-Path $PSScriptRoot -Parent))
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
$tz = [TimeZoneInfo]::FindSystemTimeZoneById('W. Europe Standard Time')
$inv = [Globalization.CultureInfo]::InvariantCulture
function To-Utc([string]$s) {
  $d = [datetime]::ParseExact($s, 'yyyy-MM-dd HH:mm:ss', $inv)
  [TimeZoneInfo]::ConvertTimeToUtc($d, $tz).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", $inv)
}
$sql = [IO.File]::ReadAllLines((Join-Path $Root 'supabase\import_history_private.sql'), $utf8)
$wRx = [regex]"^\('((?:[^']|'')*)'::text, '([^']+)'::timestamp, (?:'([^']+)'::timestamp|null::timestamp), (null|'(?:[^']|'')*')::text, \`$j\`$(.*)\`$j\`$::jsonb\),?$"
$gRx = [regex]"^\('([^']+)'::timestamp, ([\d.]+)::numeric\),?$"
$w = New-Object System.Text.StringBuilder; $g = New-Object System.Text.StringBuilder
$nw = 0; $ng = 0
foreach ($line in $sql) {
  $m = $wRx.Match($line)
  if ($m.Success) {
    $notes = if ($m.Groups[4].Value -eq 'null') { 'null' } else { ($m.Groups[4].Value.Trim("'") -replace "''", "'") | ConvertTo-Json }
    $ended = if ($m.Groups[3].Success) { '"' + (To-Utc $m.Groups[3].Value) + '"' } else { 'null' }
    if ($nw++) { [void]$w.Append(',') }
    [void]$w.Append('{"title":' + (($m.Groups[1].Value -replace "''", "'") | ConvertTo-Json) + ',"started_at":"' + (To-Utc $m.Groups[2].Value) +
                    '","ended_at":' + $ended + ',"notes":' + $notes + ',"exercises":' + $m.Groups[5].Value + '}')
    continue
  }
  $m = $gRx.Match($line)
  if ($m.Success) { if ($ng++) { [void]$g.Append(',') }; [void]$g.Append('{"measured_at":"' + (To-Utc $m.Groups[1].Value) + '","weight_kg":' + $m.Groups[2].Value + '}') }
}
$src = [IO.File]::ReadAllText((Join-Path $Root 'legacy\Fitness-Cockpit-Online.html'), $utf8)
$d = [regex]::Match($src, 'DEF=\{w:("(?:[^"\\]|\\.)*"),r:("(?:[^"\\]|\\.)*")\}')
$hist = [IO.File]::ReadAllText((Join-Path $env:OneDrive 'Nieuwe Onedrive 2025\De grote AI map\history\workout_data.csv'), $utf8) | ConvertTo-Json
$json = '{"w":[' + $w + '],"r":[' + $g + '],"origW":' + $d.Groups[1].Value + ',"origR":' + $d.Groups[2].Value + ',"histW":' + $hist + '}'
[IO.File]::WriteAllText((Join-Path $PSScriptRoot 'fixture_private.json'), $json, $utf8)
"fixture: $nw workouts, $ng wegingen"
