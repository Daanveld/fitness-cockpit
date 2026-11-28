<#
  Zet de eenmalige Hevy- en Renpho-exports om naar één SQL-bestand
  dat je in de Supabase SQL Editor plakt.

  - Leest alleen; de originele CSV's worden niet aangepast.
  - Tijden worden geïnterpreteerd als Europe/Amsterdam (incl. zomer/wintertijd).
  - Veilig om opnieuw te draaien: bestaande import-rijen worden overgeslagen.
  - Het resultaat bevat persoonlijke data en eindigt op _private.sql (gitignored).

  Gebruik:
    .\scripts\import-history.ps1 -HistoryDir "<pad naar history>" -OutFile "<pad>\import_history_private.sql"
#>
param(
  [Parameter(Mandatory)] [string] $HistoryDir,
  [Parameter(Mandatory)] [string] $OutFile
)

$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture

function ConvertTo-NullableNumber([string]$v) {
  if ([string]::IsNullOrWhiteSpace($v) -or $v -eq '--') { return $null }
  return [double]::Parse($v, $inv)
}
function ConvertTo-LocalTs([string]$v, [string]$format) {
  # Geeft 'yyyy-MM-dd HH:mm:ss' terug (lokale tijd, zonder zone)
  return [datetime]::ParseExact($v.Trim(), $format, $inv).ToString('yyyy-MM-dd HH:mm:ss', $inv)
}

# ---------------- Hevy ----------------
$hevyRows = Import-Csv -Path (Join-Path $HistoryDir 'workout_data.csv') -Encoding UTF8
$workouts = [ordered]@{}
foreach ($r in $hevyRows) {
  $key = "$($r.title)|$($r.start_time)"
  if (-not $workouts.Contains($key)) {
    $workouts[$key] = [ordered]@{
      title       = $r.title
      started     = ConvertTo-LocalTs $r.start_time 'd MMM yyyy, HH:mm'
      ended       = if ($r.end_time) { ConvertTo-LocalTs $r.end_time 'd MMM yyyy, HH:mm' } else { $null }
      description = $r.description
      exercises   = [ordered]@{}
    }
  }
  $w = $workouts[$key]
  $exKey = "$($r.exercise_title)|$($r.superset_id)"
  if (-not $w.exercises.Contains($exKey)) {
    $w.exercises[$exKey] = [ordered]@{
      exercise_title = $r.exercise_title
      superset_id    = if ($r.superset_id) { [int]$r.superset_id } else { $null }
      notes          = $r.exercise_notes
      sets           = New-Object System.Collections.ArrayList
    }
  }
  [void]$w.exercises[$exKey].sets.Add([ordered]@{
    set_index        = [int]$r.set_index
    set_type         = $r.set_type
    weight_kg        = ConvertTo-NullableNumber $r.weight_kg
    reps             = ConvertTo-NullableNumber $r.reps
    distance_km      = ConvertTo-NullableNumber $r.distance_km
    duration_seconds = ConvertTo-NullableNumber $r.duration_seconds
    rpe              = ConvertTo-NullableNumber $r.rpe
  })
}

# ---------------- Renpho ----------------
$renphoFile = Get-ChildItem -Path $HistoryDir -Filter 'RENPHO*.csv' | Select-Object -First 1
if (-not $renphoFile) { throw "Geen RENPHO*.csv gevonden in $HistoryDir" }
$renphoRows = Import-Csv -Path $renphoFile.FullName -Encoding UTF8
$weights = foreach ($r in $renphoRows) {
  [pscustomobject]@{
    measured = ConvertTo-LocalTs "$($r.Date) $($r.Time)" 'yyyy.MM.dd HH:mm:ss'
    kg       = ConvertTo-NullableNumber $r.'Weight(kg)'
  }
}
$weights = $weights | Where-Object { $_.kg -ne $null }

# ---------------- SQL schrijven ----------------
function Format-SqlText($v) { if ($null -eq $v -or $v -eq '') { 'null' } else { "'" + ($v -replace "'", "''") + "'" } }

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('-- Eenmalige import Hevy + Renpho (gegenereerd door scripts/import-history.ps1)')
[void]$sb.AppendLine("-- Gegenereerd: $((Get-Date).ToString('yyyy-MM-dd HH:mm'))  |  workouts: $($workouts.Count)  |  sets: $($hevyRows.Count)  |  wegingen: $(@($weights).Count)")
[void]$sb.AppendLine('begin;')

# Workouts: één statement met de data als VALUES-lijst (geen tijdelijke tabellen,
# die ruimt de Supabase SQL Editor op).
[void]$sb.AppendLine('with u as (select id from auth.users order by created_at limit 1),')
[void]$sb.AppendLine('w(title, started, ended, notes, exercises) as (values')
$i = 0
foreach ($w in $workouts.Values) {
  $exJson = @($w.exercises.Values) | ConvertTo-Json -Depth 6 -Compress
  if (@($w.exercises.Values).Count -eq 1) { $exJson = "[$exJson]" }
  $sep = if (++$i -lt $workouts.Count) { ',' } else { '' }
  $ended = if ($w.ended) { "'$($w.ended)'::timestamp" } else { 'null::timestamp' }
  [void]$sb.AppendLine("($(Format-SqlText $w.title)::text, '$($w.started)'::timestamp, $ended, $(Format-SqlText $w.description)::text, `$j`$$exJson`$j`$::jsonb)$sep")
}
[void]$sb.AppendLine(@'
)
insert into public.workouts (user_id, title, started_at, ended_at, notes, exercises, source)
select u.id, w.title, w.started at time zone 'Europe/Amsterdam', w.ended at time zone 'Europe/Amsterdam', w.notes, w.exercises, 'hevy-import'
from w cross join u
where not exists (
  select 1 from public.workouts x
  where x.user_id = u.id and x.source = 'hevy-import'
    and x.started_at = w.started at time zone 'Europe/Amsterdam' and x.title = w.title);
'@)

[void]$sb.AppendLine('with u as (select id from auth.users order by created_at limit 1),')
[void]$sb.AppendLine('g(measured, kg) as (values')
$i = 0; $wc = @($weights).Count
foreach ($g in $weights) {
  $sep = if (++$i -lt $wc) { ',' } else { '' }
  [void]$sb.AppendLine("('$($g.measured)'::timestamp, $($g.kg.ToString($inv))::numeric)$sep")
}
[void]$sb.AppendLine(@'
)
insert into public.weights (user_id, measured_at, weight_kg, source)
select u.id, g.measured at time zone 'Europe/Amsterdam', g.kg, 'renpho-import'
from g cross join u
where not exists (
  select 1 from public.weights x
  where x.user_id = u.id and x.source = 'renpho-import'
    and x.measured_at = g.measured at time zone 'Europe/Amsterdam');

commit;

-- Controle
select 'workouts' as wat, count(*) as aantal,
       min(started_at at time zone 'Europe/Amsterdam')::text as eerste,
       max(started_at at time zone 'Europe/Amsterdam')::text as laatste
from public.workouts where source = 'hevy-import'
union all
select 'sets', sum(s.n), null, null
from (select (select count(*) from jsonb_array_elements(e->'sets')) as n
      from public.workouts, jsonb_array_elements(exercises) e
      where source = 'hevy-import') s
union all
select 'wegingen', count(*),
       min(measured_at at time zone 'Europe/Amsterdam')::text,
       max(measured_at at time zone 'Europe/Amsterdam')::text
from public.weights where source = 'renpho-import';
'@)

[System.IO.File]::WriteAllText($OutFile, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))
"Klaar: $OutFile"
"  workouts: $($workouts.Count)"
"  sets:     $($hevyRows.Count)"
"  wegingen: $wc"
