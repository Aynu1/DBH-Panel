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
if ($list.Count -ne 3) {throw 'Bad archive'}
$list | Format-Table Name,Length
if ((Get-FileHash "$test\pack\Roadside.exe").Hash -ne (Get-FileHash "$root\dist\Roadside.exe").Hash) {throw 'Inconsistent standalone EXE'}
if (!(Select-String -LiteralPath "$test\pack\Install.cmd" -SimpleMatch 'Roadside.exe" --install')) {throw 'Install entry point'}
$single=Join-Path $test 'Standalone'
New-Item -ItemType Directory -Path $single | Out-Null
Copy-Item "$root\dist\Roadside.exe" -Destination $single
Add-Type -AssemblyName PresentationFramework
$panelType=[Reflection.Assembly]::LoadFile("$single\Roadside.exe").GetType('Roadside')
$flags=[Reflection.BindingFlags]'Static,NonPublic'
$stage=Join-Path $test 'Extracted setup'
$panelType.GetMethod('ExtractSetup',$flags).Invoke($null,@([string]$stage))
function Test-Detection([string]$expected) {
    $result=$panelType.GetMethod('CheckInstallation',$flags).Invoke($null,@([string]$bin))
    if ($result -ne $expected) { throw "Expected $expected, got $result" }
}
Test-Detection 'missingmod'
$dest=Join-Path $env:LOCALAPPDATA 'RoadsideDBH'
& powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "$stage\Install.ps1" -GameDir $game -NoShortcut -InteractiveInstall
if ($LASTEXITCODE) {throw 'Embedded setup failed'}
if ((Get-Content "$dest\game.txt" -Encoding UTF8) -ne $bin) {throw 'Game location not saved'}
Test-Detection 'installed'
if (Test-Path "$dest\autostart.off") {throw 'Autostart disabled by default'}
New-Item -ItemType File -Path "$dest\autostart.off" | Out-Null
Rename-Item -LiteralPath "$bin\dwmapi.dll" -NewName 'dwmapi.dll.off'
Test-Detection 'loader'
Rename-Item -LiteralPath "$bin\dwmapi.dll.off" -NewName 'dwmapi.dll'
Set-Content -LiteralPath "$bin\ue4ss\Mods\mods.txt" -Value "Roadside : 1`r`nOther : 1" -Encoding ASCII
& "$stage\Install.ps1" -GameDir $game -NoShortcut
if (!(Test-Path "$dest\autostart.off")) {throw 'Autostart preference lost on update'}
if (!(Select-String 'Other' "$bin\ue4ss\Mods\mods.txt")) {throw 'Existing configuration lost'}
if ((Get-ChildItem "$dest\Backups" -Recurse -Filter 'Garage.sav').Count -ne 2) {throw 'Backup missing'}
if (Get-ChildItem "$dest\Backups" -Recurse -Filter 'SteamTicket.sav') {throw 'Ticket copied'}
if ((Get-FileHash "$dest\Roadside.exe").Hash -ne (Get-FileHash "$root\dev\Roadside.exe").Hash) {throw 'Panel mismatch'}
if ((Get-FileHash "$bin\ue4ss\Mods\Roadside\Scripts\main.lua").Hash -ne (Get-FileHash "$root\Roadside\Scripts\main.lua").Hash) {throw 'Mod mismatch'}
Set-Content -LiteralPath "$bin\dwmapi.dll" -Value 'test'
$stopped=$false
try {& "$stage\Install.ps1" -GameDir $game -NoShortcut} catch {$stopped=$true}
if (!$stopped -or (Get-Content "$bin\dwmapi.dll") -ne 'test') {throw 'Foreign loader overwritten'}
'Standalone EXE, detection, installation, update, backup and collision tests passed'
