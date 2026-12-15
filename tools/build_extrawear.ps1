param(
  [string]$GameDir = (Resolve-Path (Join-Path $PSScriptRoot "..\..\..\..")).Path,
  [string]$OutFile = (Join-Path $PSScriptRoot "..\Data\ExtraWear.lua")
)
# Builds Data/ExtraWear.lua from the client's own spell tables: every look a
# spell keeps on a character while its aura lasts (Shadowform's dark body, Ice
# Barrier, Power Word: Shield, webs, cyclones...). DMorph's Extra wear tab puts
# them on through DmorphHelper_SetAura (v17): the game draws a spell's state
# look for the auras it finds in the unit's aura fields.
#
#   powershell -ExecutionPolicy Bypass -File tools\build_extrawear.ps1 [-GameDir C:\Games\OctoWoW]
#
# Spell.dbc field 115 is the spell's SpellVisual (checked on Shadowform 15473 ->
# 3619, Retail's ID too), SpellVisual field 4 its state kit, SpellVisualKit
# fields 3-13 its effect models (SpellVisualEffectName field 2 = file). One
# line per state kit (spells sharing a look count once), named after the
# plainest spell that has it. A table that doesn't read as expected writes an
# empty list with a warning.
# Runs on Windows PowerShell 5.1, no Python or Lua needed.

$ErrorActionPreference = "Stop"
Add-Type -Path (Join-Path $PSScriptRoot "MpqDbc.cs")

function Get-Priority([string]$name) {
  $base = [IO.Path]::GetFileNameWithoutExtension($name).ToLowerInvariant()
  if ($base -eq "patch") { return 100 }
  if ($base -match '^patch-([0-9])$') { return 100 + [int]$matches[1] }
  if ($base -match '^patch-([a-z])$') { return 200 + [int][char]$matches[1] }
  return 0
}

$dataDir = Join-Path $GameDir "Data"
if (-not (Test-Path $dataDir)) { throw "No Data folder in $GameDir" }
$mpqs = @()
foreach ($file in Get-ChildItem $dataDir -Filter *.mpq) {
  # Archives made by the model porting tool (marked with DmorphPort.txt) are only on that PC.
  try { $m = New-Object Mpq $file.FullName; if ($m.Has("DmorphPort.txt")) { continue }; $mpqs += $m } catch { Write-Output ("skipped {0}: {1}" -f $file.Name, $_.Exception.Message) }
}
$mpqs = @($mpqs | Sort-Object @{ Expression = { Get-Priority $_.Name } }, Name)
$files = New-Object GameFiles (,[Mpq[]]$mpqs)

function Read-Newest([string]$name) {
  for ($i = $mpqs.Count - 1; $i -ge 0; $i--) {
    $bytes = $mpqs[$i].Read($name)
    if ($bytes) { return New-Object Dbc (,$bytes) }
  }
  return $null
}

function Test-GameFile([string]$path) {
  if (-not $path) { return $false }
  $lower = $path.ToLowerInvariant()
  if ($lower.EndsWith(".mdx") -or $lower.EndsWith(".mdl")) { return $files.Has($path.Substring(0, $path.Length - 4) + ".m2") }
  return $files.Has($path)
}

function Get-BaseName([string]$path) {
  $name = ($path -split '[\\/]')[-1]
  $dot = $name.LastIndexOf('.')
  if ($dot -gt 0) { $name = $name.Substring(0, $dot) }
  return $name
}

# Names that are a developer's, not a player's.
$UGLY = '(?i)dnd|test|copy|visual|jeff|dummy|^tag:|zzold|qa |\(|\[|deprecated|unused|placeholder|^sol |rotate 360|damage car|explode bug|^quest |^create |^summon |^\s*$'

$spell = Read-Newest "DBFilesClient\Spell.dbc"
$vis = Read-Newest "DBFilesClient\SpellVisual.dbc"
$kit = Read-Newest "DBFilesClient\SpellVisualKit.dbc"
$eff = Read-Newest "DBFilesClient\SpellVisualEffectName.dbc"
$lines = New-Object System.Collections.ArrayList
$note = ""
$ok = $spell -and $vis -and $kit -and $eff -and $spell.Fields -gt 120 -and $vis.Fields -gt 4 -and $kit.Fields -gt 13 -and $eff.Fields -gt 2
if ($ok) {
  $visRow = @{}; for ($r = 0; $r -lt $vis.Count; $r++) { $visRow[$vis.Int($r, 0)] = $r }
  $kitRow = @{}; for ($r = 0; $r -lt $kit.Count; $r++) { $kitRow[$kit.Int($r, 0)] = $r }
  $effFile = @{}; for ($r = 0; $r -lt $eff.Count; $r++) { $effFile[$eff.Int($r, 0)] = $eff.TryStr($r, 2) }
  # The layout check: Shadowform (15473) must lead to a state kit with a model.
  $check = $false
  for ($r = 0; $r -lt $spell.Count; $r++) {
    if ($spell.Int($r, 0) -eq 15473) {
      $v = $spell.Int($r, 115)
      $check = ($spell.TryStr($r, 120) -eq "Shadowform") -and $visRow.ContainsKey($v) -and $kitRow.ContainsKey($vis.Int($visRow[$v], 4))
    }
  }
  if (-not $check) { $ok = $false }
}
if ($ok) {
  # 15 Dec 2026 (user: "every extra should work and mean something, not shit data"):
  # a look is what the state kit DRAWS: its models plus its body tints
  # (SpellVisualKit fields 15-18 = effect kinds, 19-22 their first value; Shadowform,
  # seen working, has 1 = colour glow (value = RGB as a float) and 14 = see-through;
  # 11 = frozen still, as on Petrify). Kits that draw neither are left out, and kits
  # that draw the same thing are one look. Each look gets a category ("Aura: ",
  # "Shadow: "...) like the ported pack's, so it shows under that button too.
  $canTint = $kit.Fields -ge 23
  function Get-ColourName([int]$bits) {
    $rgb = [int][BitConverter]::ToSingle([BitConverter]::GetBytes($bits), 0)
    $r = ($rgb -shr 16) -band 255; $g = ($rgb -shr 8) -band 255; $b = $rgb -band 255
    $max = [Math]::Max($r, [Math]::Max($g, $b)); $min = [Math]::Min($r, [Math]::Min($g, $b))
    if ($max -lt 60) { return "Black" }
    if ($max - $min -lt 40) { if ($max -gt 200) { return "White" } else { return "Grey" } }
    $d = [double]($max - $min)
    if ($max -eq $r) { $h = 60 * ((($g - $b) / $d) % 6) } elseif ($max -eq $g) { $h = 60 * ((($b - $r) / $d) + 2) } else { $h = 60 * ((($r - $g) / $d) + 4) }
    if ($h -lt 0) { $h += 360 }
    if ($h -lt 15 -or $h -ge 340) { return "Red" }
    if ($h -lt 40) { return "Orange" }
    if ($h -lt 70) { return "Yellow" }
    if ($h -lt 160) { return "Green" }
    if ($h -lt 200) { return "Teal" }
    if ($h -lt 255) { return "Blue" }
    if ($h -lt 300) { return "Purple" }
    return "Pink"
  }
  # What a kit's tints look like, in words ("Red glow, frozen still"); "" = none we know.
  function Get-Tints([int]$row) {
    if (-not $canTint) { return "" }
    $parts = @()
    foreach ($i in 0..3) {
      $kind = $kit.Int($row, 15 + $i); $value = $kit.Int($row, 19 + $i)
      if ($kind -eq 1 -and $value -gt 0) { $parts += (Get-ColourName $value) + " glow" }
      elseif ($kind -eq 11) { $parts += "frozen still" }
      elseif ($kind -eq 14) { $parts += "see-through" }
    }
    return (@($parts | Select-Object -Unique) -join ", ")
  }
  # The category a look of the game's own goes under, from its models and name.
  function Get-Category([string]$models, [string]$name) {
    $m = $models.ToLowerInvariant()
    if (-not $m) { return "Body: " }
    if ($m -match 'flag') { return "Banner: " }
    if ($m -match 'backpack') { return "Bag: " }
    if ($m -match 'parachute_wings') { return "Wings: " }
    if ($m -match 'scytheofelune|abyssal_ball') { return "Orb: " }
    if ($m -match 'shield|barrier|bubble|reflect|antimagic|barkskin|deterrence|bulwark|blessingofprotection|bonearmor|ward|prison|movementimmunity|stoneskin|lesserheal') { return "Aura: " }
    if ($m -match 'shadow|ghost|corruption|pestilence|enslave|banish|fear_state_base|harmundead|soulfunnel|lifetap|nefarian|unholy|cripple|darkharvest|disease|necro|curse') { return "Shadow: " }
    if ($m -match 'fire|immolate|flame|burn|inferno|lava|ice|frost|freez|snow|water|cyclone|lightning|earth|sand|dust|thorns|roots|nature|insect|swarm|web|storm|mana|arcane|holy|divine|renew|rejuv|starshards|moonbeam|illumination|brilliance|retribution|aura') { return "Element: " }
    return ""
  }
  # A readable name from a model file when no spell name is a player's ("Ghost_state" -> "Ghost").
  function Get-ModelName([string]$model) {
    $n = ($model -split ', ')[0] -replace '(?i)_(state|base|chest|head|hand|impact|precast|cast|low|med|high|uber|q|spell|missile)(?=_|$)', '' -replace '_', ' '
    $n = [regex]::Replace($n, '([a-z])([A-Z])', '$1 $2').Trim()
    if ($n) { $n = $n.Substring(0, 1).ToUpperInvariant() + $n.Substring(1) }
    return $n
  }
  $looks = @{}; $kitLook = @{}
  for ($r = 0; $r -lt $spell.Count; $r++) {
    $v = $spell.Int($r, 115)
    if (-not $visRow.ContainsKey($v)) { continue }
    $s = $vis.Int($visRow[$v], 4)
    if ($s -le 0 -or -not $kitRow.ContainsKey($s)) { continue }
    if (-not $kitLook.ContainsKey($s)) {
      $models = New-Object System.Collections.ArrayList
      foreach ($f in 3..13) {
        $e = $kit.Int($kitRow[$s], $f)
        # OctoWoW's G\M000... files are "Ghost_" copies of effects listed already (spells 70000+).
        if ($e -gt 0 -and $effFile.ContainsKey($e) -and $effFile[$e] -notmatch '(?i)^G\\M\d+\.' -and (Test-GameFile $effFile[$e])) { [void]$models.Add((Get-BaseName $effFile[$e])) }
      }
      $list = @($models | Select-Object -Unique)
      $tints = Get-Tints $kitRow[$s]
      # Nothing drawn: no model of the game's and no tint we can name.
      $kitLook[$s] = $(if ($list.Count -or $tints) { (($list | Sort-Object) -join ', ') + "|" + $tints } else { "" })
      if ($kitLook[$s] -and -not $looks.ContainsKey($kitLook[$s])) {
        $looks[$kitLook[$s]] = @{ spells = New-Object System.Collections.ArrayList; models = $list; tints = $tints }
      }
    }
    if (-not $kitLook[$s]) { continue }
    [void]$looks[$kitLook[$s]].spells.Add([pscustomobject]@{ id = $spell.Int($r, 0); name = "$($spell.TryStr($r, 120))" })
  }
  $taken = @{}
  # Looks most spells share first, so a clash renames the rarer one; same order every run.
  foreach ($key in @($looks.Keys | Sort-Object { -$looks[$_].spells.Count }, { $_ })) {
    $look = $looks[$key]
    $all = @($look.spells)
    $nice = @($all | Where-Object { $_.name -notmatch $UGLY })
    # The name most of its spells share (Shadowform, not one boss's copy), then the shortest.
    $pool = @($(if ($nice.Count) { $nice } else { $all }))
    $count = @{}; foreach ($p in $pool) { $count[$p.name] = 1 + [int]$count[$p.name] }
    $pick = @($pool | Sort-Object { -$count[$_.name] }, { $_.name.Length }, id)[0]
    $others = @($nice | ForEach-Object { $_.name } | Where-Object { $_ -ne $pick.name } | Select-Object -Unique | Select-Object -First 4)
    $models = $look.models -join ', '
    $cat = Get-Category $models $pick.name
    if ($cat -eq "Body: ") {
      # A tint only: named by what it does, the spells that have it in the info column.
      $name = $look.tints.Substring(0, 1).ToUpperInvariant() + $look.tints.Substring(1)
      $others = @(@($pick.name) + $others | Where-Object { $_ -and $_ -notmatch $UGLY } | Select-Object -Unique | Select-Object -First 4)
    } else {
      $name = $(if ($nice.Count) { $pick.name } else { Get-ModelName $models })
    }
    $name = $cat + ($name -replace "`t", " ")
    # Two looks under one name: the second is told apart by its first model.
    if ($taken.ContainsKey($name.ToLowerInvariant())) {
      if ($cat -eq "Body: ") { continue }
      $name = "$name ($(Get-ModelName $models))"
      if ($taken.ContainsKey($name.ToLowerInvariant())) { continue }
    }
    $taken[$name.ToLowerInvariant()] = $true
    [void]$lines.Add([pscustomobject]@{ key = $name.ToLowerInvariant() + [char]1 + $pick.id.ToString("D8"); text =
      "$($pick.id)`t$name`t$(($others -join '; ') -replace "`t", ' ')`t$models" })
  }
  $note = "{0} looks from {1} spells" -f $lines.Count, $spell.Count
} else {
  Write-Output "warning: the spell tables don't read as expected (Shadowform check failed), so Data/ExtraWear.lua is empty"
}

$arr = $lines.ToArray()
$keys = New-Object string[] $arr.Length
for ($i = 0; $i -lt $arr.Length; $i++) { $keys[$i] = $arr[$i].key }
[Array]::Sort($keys, $arr, [System.Collections.IComparer][StringComparer]::Ordinal)
$utf8 = New-Object System.Text.UTF8Encoding($false)
$sb = New-Object System.Text.StringBuilder
[void]$sb.Append("-- Generated by tools/build_extrawear.ps1 from the client's files. Do not edit.`n")
[void]$sb.Append("-- Every look a spell keeps on a character while its aura lasts, one per line:`n")
[void]$sb.Append("-- spellID<TAB>name<TAB>other spells with this look (; between)<TAB>effect models.`n")
[void]$sb.Append("DmorphOcto_ExtraWearData = [[`n")
foreach ($l in $arr) { [void]$sb.Append($l.text + "`n") }
[void]$sb.Append("]]`n")
[IO.File]::WriteAllText([IO.Path]::GetFullPath($OutFile), $sb.ToString(), $utf8)

# Data/ShotVisuals.lua (2.35.0): missiles for the Arrows list (DmorphHelper v18
# swaps your ranged attacks' visual; seen in game 30 Oct: 225 the fire wand
# bolt flies, 5 (bow) has no missile of its own). Every spell with a travel
# speed (Spell.dbc field 37: Fireball 133 = 24, Frostbolt 116 = 28) flies its
# visual (field 115): one line per visual, named after the plainest spell name
# most of its spells share.
$shots = New-Object System.Collections.ArrayList
if ($ok) {
  $byVisual = @{}
  for ($r = 0; $r -lt $spell.Count; $r++) {
    $speed = [BitConverter]::ToSingle([BitConverter]::GetBytes($spell.Int($r, 37)), 0)
    $v = $spell.Int($r, 115)
    if ($speed -le 0 -or $v -le 0 -or -not $visRow.ContainsKey($v)) { continue }
    $n = $spell.TryStr($r, 120)
    if (-not $n -or $n -match $UGLY) { continue }
    if (-not $byVisual.ContainsKey($v)) { $byVisual[$v] = @{} }
    $byVisual[$v][$n] = 1 + [int]$byVisual[$v][$n]
  }
  # 2.38.0: only visuals that fly a missile (SpellVisual field 6 has missile, 7 its
  # SpellVisualEffectName), with the missile model's file name as a third column so
  # DMorph can tell arrows, bolts and bullets from spell missiles.
  # 15 Dec 2026: one line per missile model (24 spells fly the same goo bolt: one
  # look), named after the spells most often using it, and only models the game has.
  $byModel = @{}
  foreach ($v in $byVisual.Keys) {
    $row = $visRow[$v]
    if ($vis.Int($row, 6) -eq 0) { continue }
    $file = $effFile[$vis.Int($row, 7)]
    if (-not $file -or $file -match '(?i)^G\\M\d+\.' -or -not (Test-GameFile $file)) { continue }
    $model = [IO.Path]::GetFileNameWithoutExtension($file)
    $names = $byVisual[$v]
    $uses = 0; foreach ($n in $names.Keys) { $uses += $names[$n] }
    $best = @($names.Keys | Sort-Object { -$names[$_] }, { $_.Length })[0]
    $key = $model.ToLowerInvariant()
    if (-not $byModel.ContainsKey($key) -or $byModel[$key].uses -lt $uses) { $byModel[$key] = @{ v = $v; best = $best; model = $model; uses = $uses } }
  }
  $named = @{}
  # Missiles only quest or NPC spells fly, named after what they look like (by model).
  $SHOT_NAMES = @{ deathbolt_missile_low = "Death Bolt"; mug_missile = "Flying Mug"; zig_missile = "Zigzag Bolt";
    holy_missile_low = "Holy Bolt"; missile_flare = "Flare (small)"; bouldergiant_missile = "Giant Boulder"; noname_area = "" }
  foreach ($e in @($byModel.Values | Sort-Object { -$_.uses }, { $_.model })) {
    $best = $e.best
    $fixed = $SHOT_NAMES[$e.model.ToLowerInvariant()]
    if ($fixed -eq "") { continue }
    if ($fixed) { $best = $fixed }
    # Two models first used by one spell name: the later one says its model.
    if ($named.ContainsKey($best.ToLowerInvariant())) { $best = "$best ($($e.model -replace '_', ' '))" }
    $named[$best.ToLowerInvariant()] = $true
    [void]$shots.Add([pscustomobject]@{ key = $best.ToLowerInvariant() + [char]1 + $e.v.ToString("D6"); text = "$($e.v)`t$($best -replace "`t", ' ')`t$($e.model)" })
  }
}
$sarr = @($shots | Sort-Object key)
$sb = New-Object System.Text.StringBuilder
[void]$sb.Append("-- Generated by tools/build_extrawear.ps1 from the client's files. Do not edit.`n")
[void]$sb.Append("-- Every missile a ranged attack can fly: spellVisualID<TAB>name<TAB>missile model.`n")
[void]$sb.Append("DmorphOcto_ShotVisualData = [[`n")
foreach ($s in $sarr) { [void]$sb.Append($s.text + "`n") }
[void]$sb.Append("]]`n")
[IO.File]::WriteAllText([IO.Path]::GetFullPath((Join-Path $PSScriptRoot "..\Data\ShotVisuals.lua")), $sb.ToString(), $utf8)
"Shot visuals: $($sarr.Count) missiles"
"Extra wear: $note -> $OutFile"
