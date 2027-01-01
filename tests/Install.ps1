$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$test=Join-Path $root ('dev\test-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$game=Join-Path $test 'Steam Library\Drive Beyond Horizons'
$bin=Join-Path $game 'DriveBeyondHorizons\Binaries\Win64'
$env:LOCALAPPDATA=Join-Path $test 'Local AppData'
$save=Join-Path $env:LOCALAPPDATA 'DriveBeyondHorizons\Saved\SaveGames'
New-Item -ItemType Directory -Force -Path $bin,$save | Out-Null
New-Item -ItemType File -Path "$bin\DriveBeyondHorizons-Win64-Shipping.exe","$save\Garage.sav","$save\SteamTicket.sav" | Out-Null
Expand-Archive "$root\dist\Roadside-Coop.zip" "$test\pack"
$list=Get-ChildItem "$test\pack" -File -Recurse
if ($list.Count -ne 6) {throw 'Bad archive'}
$list | Format-Table Name,Length
$dest=Join-Path $env:LOCALAPPDATA 'RoadsideDBH'
& "$test\pack\Install.ps1" -GameDir $game -NoShortcut
Set-Content -LiteralPath "$bin\ue4ss\Mods\mods.txt" -Value "Roadside : 1`r`nOther : 1" -Encoding ASCII
& "$test\pack\Install.ps1" -GameDir $game -NoShortcut
if (!(Select-String 'Other' "$bin\ue4ss\Mods\mods.txt")) {throw 'Existing configuration lost'}
if ((Get-ChildItem "$dest\Backups" -Recurse -Filter 'Garage.sav').Count -ne 2) {throw 'Backup missing'}
if (Get-ChildItem "$dest\Backups" -Recurse -Filter 'SteamTicket.sav') {throw 'Ticket copied'}
if ((Get-FileHash "$dest\Roadside.exe").Hash -ne (Get-FileHash "$root\dev\Roadside.exe").Hash) {throw 'Panel mismatch'}
if ((Get-FileHash "$bin\ue4ss\Mods\Roadside\Scripts\main.lua").Hash -ne (Get-FileHash "$root\Roadside\Scripts\main.lua").Hash) {throw 'Mod mismatch'}
Set-Content -LiteralPath "$bin\dwmapi.dll" -Value 'test'
$stopped=$false
try {& "$test\pack\Install.ps1" -GameDir $game -NoShortcut} catch {$stopped=$true}
if (!$stopped -or (Get-Content "$bin\dwmapi.dll") -ne 'test') {throw 'Foreign loader overwritten'}
'Installation, update, backup and collision tests passed'
