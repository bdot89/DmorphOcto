# Renders the DMorph 4.0 release posters (docs/src/release/*.html) to docs/art/<name>.jpg with Edge headless.
# Posters read the user's 15 Dec 2026 screenshots straight from C:\Games\OctoWoW\Screenshots (not in git).
#   powershell -File render.ps1 [name ...]       (no names = all)
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Only)
$here = $PSScriptRoot
$out = Join-Path $here "..\..\art"
New-Item -ItemType Directory -Force $out | Out-Null
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
$ffmpeg = "C:\Program Files\Krita (x64)\bin\ffmpeg.exe"
$tmp = Join-Path $env:TEMP "dmorph-posters"
New-Item -ItemType Directory -Force $tmp | Out-Null
foreach ($f in Get-ChildItem $here -Filter "*.html") {
  $name = $f.BaseName
  if ($Only -and $name -notin $Only) { continue }
  $size = "2048,2048"
  $m = Select-String -Path $f.FullName -Pattern 'data-size="(\d+),(\d+)"' | Select-Object -First 1
  if ($m) { $size = $m.Matches[0].Groups[1].Value + "," + $m.Matches[0].Groups[2].Value }
  $png = Join-Path $tmp "$name.png"
  Remove-Item $png -ErrorAction SilentlyContinue
  & $edge --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 "--window-size=$size" --allow-file-access-from-files `
    --virtual-time-budget=4000 "--screenshot=$png" ("file:///" + ($f.FullName -replace '\\', '/')) 2>$null | Out-Null
  $w = 0; while (-not (Test-Path $png) -and $w -lt 60) { Start-Sleep -Milliseconds 500; $w++ }
  & $ffmpeg -hide_banner -loglevel error -i $png -q:v 2 -y (Join-Path $out "$name.jpg")
  "{0,-22} {1,8:N0} KB" -f $name, ((Get-Item (Join-Path $out "$name.jpg")).Length / 1KB)
}
