<#
  Bouwt de openbare app-template uit de (persoonlijke) bron-app.

  Invoer : legacy\Fitness-Cockpit-Online.html          (prive, gitignored)
           scripts\personal_terms_private.txt          (prive, gitignored)
  Uitvoer: app\app.template.html                       (openbaar, zonder persoonlijke tekst)
           supabase\personal_pack_private.json         (prive: de uitgeknipte teksten)
           supabase\personal_pack_private.sql          (prive: plakken in Supabase SQL Editor)

  Werkwijze:
   1. De ingebakken Hevy/Renpho-data (DEF={w:"...",r:"..."}) wordt vervangen door
      window.__FC_DEF; de loader vult die na inloggen uit Supabase.
   2. Er komt een marker <!--FC:BOOT--> voor het app-script (daar zet de loader
      de Supabase-stekker neer).
   3. Elk stuk tekst met een persoonlijke term wordt vervangen door een label
      @@FCn@@. De teksten gaan naar het prive-pakket.
   4. Controle: labels terugzetten moet EXACT de bron opleveren (op stap 1+2 na),
      anders stopt het script met een fout.
#>
param(
  [string] $Root = (Split-Path $PSScriptRoot -Parent)
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)

$srcPath   = Join-Path $Root 'legacy\Fitness-Cockpit-Online.html'
$termsPath = Join-Path $Root 'scripts\personal_terms_private.txt'
$outTpl    = Join-Path $Root 'app\app.template.html'
$outJson   = Join-Path $Root 'supabase\personal_pack_private.json'
$outSql    = Join-Path $Root 'supabase\personal_pack_private.sql'

$src = [IO.File]::ReadAllText($srcPath, $utf8)
if ($src.Contains('@@FC')) { throw 'Bron bevat al @@FC; labelformaat botst.' }

# ---- 1. data eruit ----
$defRx = [regex]'DEF=\{w:"(?:[^"\\]|\\.)*",r:"(?:[^"\\]|\\.)*"\}'
$m = $defRx.Matches($src)
if ($m.Count -ne 1) { throw "Verwachtte precies 1 DEF-blok, gevonden: $($m.Count)" }
$defOrig = $m[0].Value
$DEF_NEW = 'DEF=window.__FC_DEF'
$target = $src.Remove($m[0].Index, $m[0].Length).Insert($m[0].Index, $DEF_NEW)

# ---- 2. marker voor het app-script ----
$MARK = '<!--FC:BOOT-->'
$si = $target.IndexOf('<script>')
if ($si -lt 0 -or $target.IndexOf('<script>', $si + 1) -ge 0) { throw 'Verwachtte precies 1 <script>-tag.' }
$target = $target.Insert($si, $MARK)

# ---- 3. persoonlijke tekst knippen ----
$terms = Get-Content $termsPath -Encoding UTF8 | Where-Object { $_ -and -not $_.StartsWith('#') }
$termRx = [regex]::new('(' + ($terms -join ')|(') + ')', 'IgnoreCase')
$delims = [char[]]@('"', "'", '`', '<', '>', "`n", "`r")
$MAXSPAN = 600

$spans = New-Object System.Collections.Generic.List[int[]]
foreach ($hit in $termRx.Matches($target)) {
  $a = $hit.Index; $b = $hit.Index + $hit.Length
  $l = if ($a -gt 0) { $target.LastIndexOfAny($delims, ($a - 1)) } else { -1 }
  $r = $target.IndexOfAny($delims, $b)
  $s = if ($l -ge 0 -and ($a - $l) -le $MAXSPAN) { $l + 1 } else { $a }
  $e = if ($r -ge 0 -and ($r - $b) -le $MAXSPAN) { $r } else { $b }
  $spans.Add([int[]]@($s, $e))
}
# samenvoegen van overlappende stukken
$sorted = @($spans | Sort-Object { $_[0] })
$merged = New-Object System.Collections.Generic.List[int[]]
foreach ($sp in $sorted) {
  if ($merged.Count -and $sp[0] -le $merged[$merged.Count-1][1]) {
    $last = $merged[$merged.Count-1]; if ($sp[1] -gt $last[1]) { $last[1] = $sp[1] }
  } else { $merged.Add(@($sp[0], $sp[1])) }
}

$pack = [ordered]@{}; $byText = @{}; $n = 0
$sb = New-Object System.Text.StringBuilder; $pos = 0
foreach ($sp in $merged) {
  $text = $target.Substring($sp[0], $sp[1] - $sp[0])
  if ($text.Contains($MARK) -or $text.Contains($DEF_NEW)) { throw 'Knipstuk raakt marker of data-anker.' }
  if (-not $byText.ContainsKey($text)) { $n++; $tok = "@@FC$n@@"; $byText[$text] = $tok; $pack[$tok] = $text }
  [void]$sb.Append($target, $pos, $sp[0] - $pos).Append($byText[$text]); $pos = $sp[1]
}
[void]$sb.Append($target, $pos, $target.Length - $pos)
$tpl = $sb.ToString()

# ---- 4. controle ----
$check = [regex]::Replace($tpl, '@@FC\d+@@', { param($mm) $pack[$mm.Value] })
if ($check -ne $target) { throw 'CONTROLE MISLUKT: terugzetten levert niet exact de bron op.' }
$back = $check.Replace($MARK, '').Replace($DEF_NEW, $defOrig)
if ($back -ne $src) { throw 'CONTROLE MISLUKT: verschil met originele app buiten data/marker.' }
$left = $termRx.Matches($tpl)
if ($left.Count) { throw "CONTROLE MISLUKT: nog $($left.Count) persoonlijke termen in template." }

# ---- vingerafdruk: de loader controleert of het pakket in Supabase bij deze template hoort ----
$canon = New-Object System.Text.StringBuilder
foreach ($k in ($pack.Keys | Sort-Object { [int]($_ -replace '\D', '') })) { [void]$canon.Append($k).Append([char]0).Append($pack[$k]).Append([char]1) }
$sha = [Security.Cryptography.SHA256]::Create()
$hash = -join ($sha.ComputeHash($utf8.GetBytes($canon.ToString())) | ForEach-Object { $_.ToString('x2') })
$tpl = $tpl.Replace('<!--FC:BOOT-->', "<!--FC:PACK:$hash--><!--FC:BOOT-->")

# ---- schrijven ----
New-Item -ItemType Directory -Force (Split-Path $outTpl) | Out-Null
[IO.File]::WriteAllText($outTpl, $tpl, $utf8)
$json = [ordered]@{ version = 1; built = (Get-Date).ToString('s'); tokens = $pack } | ConvertTo-Json -Depth 3 -Compress
[IO.File]::WriteAllText($outJson, $json, $utf8)
$sql = "-- Persoonlijk pakket voor de app (PRIVE). Plakken in Supabase SQL Editor en Run.`n" +
       "insert into public.kv (user_id, key, value, device)`n" +
       "select u.id, 'personal_pack', `$p`$$json`$p`$::jsonb, 'build-script'`n" +
       "from (select id from auth.users order by created_at limit 1) u`n" +
       "where not exists (select 1 from public.kv_current k where k.user_id = u.id and k.key = 'personal_pack' and k.value = `$p`$$json`$p`$::jsonb);`n" +
       "select key, (select count(*) from jsonb_object_keys(value->'tokens')) as aantal_teksten, created_at from public.kv_current where key = 'personal_pack';`n"
[IO.File]::WriteAllText($outSql, $sql, $utf8)

"OK: exact-gelijk-controle geslaagd (pakket-vingerafdruk $($hash.Substring(0,12)))"
"  labels:         $($pack.Count)"
"  template:       $([math]::Round($tpl.Length/1KB)) KB  (bron $([math]::Round($src.Length/1KB)) KB, waarvan data $([math]::Round($defOrig.Length/1KB)) KB)"
"  persoonlijk:    $([math]::Round(($pack.Values | Measure-Object -Property Length -Sum).Sum/1KB)) KB"
