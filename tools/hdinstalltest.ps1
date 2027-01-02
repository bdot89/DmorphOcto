param($Root)
# the WoW check is taken out of the copy only: this runs on pretend folders
$ErrorActionPreference="Stop"; $fails=0; $n=0
function Ok($w,$c){ $script:n++; if($c){}else{$script:fails++; "FAIL $w"} }
$src = Get-Content "C:\Games\OctoWoW\_Packs\hdswitch\Install-HdTest.ps1" | Where-Object { $_ -notmatch 'Get-Process' }
$from="$Root\src"; New-Item -ItemType Directory -Force "$from\helper","$from\hdswitch-addon\HDSwitch" | Out-Null; Set-Content "$from\helper\DmorphHelper.dll" "new helper"; Set-Content "$from\hdswitch-addon\HDSwitch\a.lua" "a"
foreach($dm in $true,$false){
  $g="$Root\g$dm"; $k="$Root\k$dm"; New-Item -ItemType Directory -Force "$g\Data","$g\Interface\AddOns","$k\ready" | Out-Null; $src | Set-Content "$k\i.ps1"
  Set-Content "$g\dlls.txt" "nampower.dll"; Set-Content "$g\DmorphHelper.dll" "oldhelper"
  foreach($x in "B","D","E","H","C","S","M","R"){ Set-Content "$g\Data\patch-hd-$x.mpq" "old$x" }; Set-Content "$g\Data\patch-hd-zz.mpq" "zz"
  if($dm){ Set-Content "$g\Data\patch-Z-octo-core.mpq" "core"; Set-Content "$g\Data\patch-Z-zzhd.mpq" "zzhd" }
  foreach($x in "A","T","G","H","R"){ Set-Content "$k\ready\patch-hd-$x.mpq" "new$x" }
  foreach($x in "A","C","G","S","T"){ Set-Content "$k\ready\patch-hd-${x}2.mpq" "hd${x}2"; Set-Content "$k\ready\patch-Z-zhd-${x}2.mpq" "z${x}2" }
  New-Item -ItemType Directory -Force "$g\Interface\AddOns\DmorphOcto\Data","$k\core-slim","$k\addon\Data" | Out-Null; Set-Content "$k\core-slim\patch-Z-octo-core.mpq" "slimcore"
  function Sha($p){ (Get-FileHash $p).Hash }
  $ad="$g\Interface\AddOns\DmorphOcto"; Set-Content "$ad\UI.lua" "oldui"; Set-Content "$ad\Data\x.lua" "oldx"; Set-Content "$ad\mine.lua" "mine"; Set-Content "$k\addon\UI.lua" "newui"; Set-Content "$k\addon\Data\x.lua" "newx"; Set-Content "$k\addon\HdUI.lua" "hd"
  Set-Content "$k\addon\files.txt" @("$(Sha "$ad\UI.lua") $(Sha "$k\addon\UI.lua") UI.lua","$(Sha "$ad\Data\x.lua") $(Sha "$k\addon\Data\x.lua") Data\x.lua","new $(Sha "$k\addon\HdUI.lua") HdUI.lua")
  if($dm){ Set-Content "$k\core-slim\replaces.sha256" "0"; $threw=$false; try{ & "$k\i.ps1" -Game $g -Source $from | Out-Null }catch{$threw=$_.Exception.Message -match "core pack"}; Ok "refuses another core" ($threw -and (Get-Content "$g\DmorphHelper.dll") -eq "oldhelper" -and (Get-Content "$ad\UI.lua") -eq "oldui"); Set-Content "$k\core-slim\replaces.sha256" (Sha "$g\Data\patch-Z-octo-core.mpq")
    $threw=$false; try{ & "$k\i.ps1" -Game $g -Source $from | Out-Null }catch{$threw=$_.Exception.Message -match "too old"}; Ok "refuses an old helper" ($threw -and (Get-Content "$g\DmorphHelper.dll") -eq "oldhelper"); Set-Content "$from\helper\DmorphHelper.dll" "new helper DmorphHelper_GetLooks" }
  Set-Content "$ad\UI.lua" "somebody"; $threw=$false; try{ & "$k\i.ps1" -Game $g -Source $from | Out-Null }catch{$threw=$_.Exception.Message -match "UI.lua"}; Ok "$dm refuses a changed addon file" ($threw -and (Get-Content "$g\DmorphHelper.dll") -eq "oldhelper"); Set-Content "$ad\UI.lua" "oldui"
  $count=(Get-ChildItem $g,$k -Recurse -File -Filter *.mpq).Count
  # a missing table pack: refused, nothing changed
  Move-Item "$k\ready\patch-hd-G2.mpq" "$Root\hold"; $before=(Get-ChildItem "$g\Data").Name -join ","; $threw=$false; try{ & "$k\i.ps1" -Game $g -Source $from | Out-Null }catch{$threw=$_.Exception.Message -match "G2"}
  Ok "$dm refuses without G2" ($threw -and $before -eq ((Get-ChildItem "$g\Data").Name -join ",") -and (Get-Content "$g\DmorphHelper.dll") -eq "oldhelper"); Move-Item "$Root\hold" "$k\ready\patch-hd-G2.mpq"
  & "$k\i.ps1" -Game $g -Source $from | Out-Null; $d=(Get-ChildItem "$g\Data").Name
  Ok "$dm addon files" ((Get-Content "$ad\UI.lua") -eq "newui" -and (Get-Content "$ad\Data\x.lua") -eq "newx" -and (Get-Content "$ad\HdUI.lua") -eq "hd" -and (Get-Content "$ad\mine.lua") -eq "mine")
  if($dm){ Ok "small core in, big one kept" ((Get-Content "$g\Data\patch-Z-octo-core.mpq") -eq "slimcore" -and (Get-Content "$k\before\core\patch-Z-octo-core.mpq") -eq "core") }
  Ok "$dm first tables gone" (-not ($d -match "zz"))
  foreach($x in "A","G","T"){ Ok "$dm $x under the right name" ((Test-Path "$g\Data\patch-Z-zhd-$x.mpq") -eq $dm -and (Test-Path "$g\Data\patch-hd-$x.mpq") -eq (-not $dm)) }
  foreach($x in "A","C","G","S","T"){ Ok "$dm ${x}2" ((Test-Path "$g\Data\patch-hd-${x}2.mpq") -and (Test-Path "$g\Data\patch-Z-zhd-${x}2.mpq") -eq $dm) }
  Ok "$dm new H" ((Get-Content "$g\Data\patch-hd-H.mpq") -eq "newH"); Ok "$dm old H kept" ((Get-ChildItem "$k\before\replaced" -Filter *patch-hd-H.mpq).Count -eq 1)
  Ok "$dm new R" ((Get-Content "$g\Data\patch-hd-R.mpq") -eq "newR"); Ok "$dm old R kept" ((Get-ChildItem "$k\before\replaced" -Filter *patch-hd-R.mpq).Count -eq 1)
  Ok "$dm helper" ((Get-FileHash "$g\DmorphHelper.dll").Hash -eq (Get-FileHash "$from\helper\DmorphHelper.dll").Hash); Ok "$dm nothing lost" ((Get-ChildItem $g,$k -Recurse -File -Filter *.mpq).Count -eq $count+[int]$dm)
  & "$k\i.ps1" -Game $g -Source $from -Undo -Only "A T G" | Out-Null; Ok "$dm A T G out" (-not ((Get-ChildItem "$g\Data").Name -match "-(A|T|G)2?\.mpq")); Ok "$dm C stays" ((Test-Path "$g\Data\patch-hd-C2.mpq") -and (Test-Path "$g\Data\patch-hd-C.mpq"))
  Ok "$dm back in ready" (@("A","T","G","A2","T2","G2" | Where-Object { Test-Path "$k\ready\patch-hd-$_.mpq" }).Count -eq 6)
  & "$k\i.ps1" -Game $g -Source $from | Out-Null; Ok "$dm in again" ((Test-Path "$g\Data\patch-hd-A2.mpq") -and -not (Test-Path "$k\ready\patch-hd-A.mpq"))
  Set-Content "$k\ready\patch-hd-A2.mpq" "newer"; & "$k\i.ps1" -Game $g -Source $from | Out-Null; Ok "$dm newer build" ((Get-Content "$g\Data\patch-hd-A2.mpq") -eq "newer")
  $threw=$false; try{ & "$k\i.ps1" -Game $g -Source $from -Undo -Only "Q" | Out-Null }catch{$threw=$true}; Ok "$dm refuses unknown letter" $threw
  & "$k\i.ps1" -Game $g -Source $from -Undo | Out-Null; $d=@(Get-ChildItem "$g\Data" | ForEach-Object { $_.Name }); Ok "$dm all out: $d" ($d.Count -eq $(if($dm){1}else{0})); Ok "$dm old helper back" ((Get-Content "$g\DmorphHelper.dll") -eq "oldhelper"); Ok "$dm addon out" (-not (Test-Path "$g\Interface\AddOns\HDSwitch"))
  Ok "$dm addon files back" ((Get-Content "$ad\UI.lua") -eq "oldui" -and (Get-Content "$ad\Data\x.lua") -eq "oldx" -and -not (Test-Path "$ad\HdUI.lua") -and (Get-Content "$ad\mine.lua") -eq "mine")
  if($dm){ Ok "big core back" ((Get-Content "$g\Data\patch-Z-octo-core.mpq") -eq "core") }
  Ok "$dm still nothing lost" ((Get-ChildItem $g,$k -Recurse -File -Filter *.mpq).Count -eq $count+1)
}
"$($n-$fails) of $n passed"
